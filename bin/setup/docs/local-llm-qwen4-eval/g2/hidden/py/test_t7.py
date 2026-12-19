import asyncio
import json
import os
import struct
import tempfile

from waylaunch.plugins.compositor.sway import client as c


def test_header_little_endian_roundtrip():
    raw = b"i3-ipc" + struct.pack("<II", 5, 7)
    h = c.IpcHeader.unpack(raw)
    assert (h.payload_length, h.message_type) == (5, 7)
    assert h.pack() == raw


def test_send_command_against_fake_sway():
    async def main() -> None:
        d = tempfile.mkdtemp(prefix="g2s", dir="/tmp")
        path = os.path.join(d, "s.sock")

        async def handle(r: asyncio.StreamReader, w: asyncio.StreamWriter) -> None:
            try:
                while True:
                    hdr = await r.readexactly(14)
                    magic, n, t = struct.unpack("<6sII", hdr)
                    assert magic == b"i3-ipc"
                    await r.readexactly(n)
                    body = json.dumps({"human_readable": "1.9", "major": 1}).encode()
                    w.write(b"i3-ipc" + struct.pack("<II", len(body), t) + body)
                    await w.drain()
            except (asyncio.IncompleteReadError, ConnectionError):
                pass

        srv = await asyncio.start_unix_server(handle, path)
        cl = c.SwayClient(path)
        await cl.start()
        try:
            res = await asyncio.wait_for(cl.send_command(c.IpcMessageType.GET_VERSION), 5)
            assert res["human_readable"] == "1.9"
        finally:
            await cl.stop()
            srv.close()

    asyncio.run(main())
