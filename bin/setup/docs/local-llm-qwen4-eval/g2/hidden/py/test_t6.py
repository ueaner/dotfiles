import asyncio
from pathlib import Path
from typing import Any

from waylaunch.cli import build_parser
from waylaunch.core.config import Config
from waylaunch.core.launcher import Launcher
from waylaunch.core.protocols import Entry


class FakeItem:
    def __init__(self) -> None:
        self.ran = False

    async def run(self, compositor: Any, returncode: int = 0) -> None:
        self.ran = True

    def __getattr__(self, name: str) -> Any:  # 协议里的其它属性给个默认值
        return "x"


class FakeProvider:
    def __init__(self, item: FakeItem) -> None:
        self.item = item

    async def items(self, config: Any, compositor: Any) -> list[FakeItem]:
        return [self.item]

    def to_entry(self, item: Any) -> Entry:
        return Entry(title="x")


class FakePicker:
    async def show(self, entries: Any, config: Any) -> tuple[int, str, int]:
        return (0, "x", 0)

    def is_cancelled(self, returncode: int) -> bool:
        return False


class FakeCompositor:
    async def start(self) -> None: ...
    async def stop(self) -> None: ...


def run(argv: list[str], tmp: Path) -> FakeItem:
    args = build_parser().parse_args(["-c", str(tmp / "none.toml"), *argv])
    config = Config.load(args)
    item = FakeItem()
    launcher = Launcher(config=config, picker=FakePicker(), item_providers=[FakeProvider(item)],
                        compositor=FakeCompositor())  # type: ignore[arg-type]
    asyncio.run(launcher.launch())
    return item


def test_parser_accepts_dry_run(tmp_path):
    build_parser().parse_args(["--dry-run"])


def test_dry_run_skips_execution(tmp_path):
    assert run(["--dry-run"], tmp_path).ran is False


def test_normal_executes(tmp_path):
    assert run([], tmp_path).ran is True
