"""SwayClient 连接生命周期的回归测试。

模拟服务端按 i3/sway IPC 规范独立实现（小端 <6sII），不复用被测代码的常量。
"""

import asyncio
import json
import os
import struct
import tempfile
from collections.abc import Awaitable, Callable

import pytest

from waylaunch.plugins.compositor.sway import client as c

type Handler = Callable[[asyncio.StreamReader, asyncio.StreamWriter], Awaitable[None]]


def _sock_path() -> str:
    # macOS 的 AF_UNIX 路径上限约 104 字节，pytest 的 tmp_path 太长
    return os.path.join(tempfile.mkdtemp(prefix="wl", dir="/tmp"), "s.sock")


def _frame(msg_type: int, body: bytes) -> bytes:
    return b"i3-ipc" + struct.pack("<II", len(body), msg_type) + body


def _replying_server(conns: list[int], drop_after_subscribe: bool) -> Handler:
    """对每个请求回 success；首个连接在订阅成功后断开，模拟 sway 重启。"""

    async def handle(r: asyncio.StreamReader, w: asyncio.StreamWriter) -> None:
        conns.append(len(conns) + 1)
        me = len(conns)
        try:
            while True:
                magic, n, t = struct.unpack("<6sII", await r.readexactly(14))
                assert magic == b"i3-ipc"
                await r.readexactly(n)
                body = json.dumps({"success": True, "human_readable": "1.9"}).encode()
                w.write(_frame(t, body))
                await w.drain()
                if drop_after_subscribe and me == 1 and t == c.IpcMessageType.SUBSCRIBE:
                    w.close()
                    return
        except (asyncio.IncompleteReadError, ConnectionError):
            pass

    return handle


def test_header_is_little_endian() -> None:
    raw = b"i3-ipc" + struct.pack("<II", 5, 7)
    header = c.IpcHeader.unpack(raw)
    assert (header.payload_length, header.message_type) == (5, 7)
    assert header.pack() == raw


def test_reconnect_restores_subscriptions_and_serves_commands() -> None:
    """断线后要能重连、恢复订阅，并继续响应命令（修复前卡在 _cleanup 和恢复订阅两处）。"""

    async def main() -> None:
        path = _sock_path()
        conns: list[int] = []
        server = await asyncio.start_unix_server(_replying_server(conns, True), path)
        client = c.SwayClient(path)
        await client.start()
        try:
            assert await client.subscribe(["window"])
            res = await asyncio.wait_for(
                _retry(lambda: client.send_command(c.IpcMessageType.GET_VERSION)), 10
            )
            assert res["human_readable"] == "1.9"
            assert len(conns) == 2
        finally:
            await asyncio.wait_for(client.stop(), 5)
            server.close()

    asyncio.run(main())


async def _retry(call: Callable[[], Awaitable[dict[str, str]]]) -> dict[str, str]:
    """断线瞬间发出的命令会失败；按调用方的正常做法重试，直到重连完成。"""
    while True:
        try:
            return await call()
        except (c.SwayIpcError, OSError):
            await asyncio.sleep(0.2)


def test_start_fails_fast_when_socket_is_dead() -> None:
    """socket 文件在但没人监听（SWAYSOCK 过期）时，start() 应报错而不是无限重连。"""

    async def main() -> None:
        path = _sock_path()
        open(path, "w").close()
        client = c.SwayClient(path)
        with pytest.raises(c.ConnectionError):
            await asyncio.wait_for(client.start(timeout=1.0), 10)
        assert not client.is_connected

    asyncio.run(main())
