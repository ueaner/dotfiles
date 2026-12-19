from pathlib import Path

import pytest

from waylaunch.plugins.provider import xdg_desktop_entry as x


def mk(tmp: Path, body: str) -> Path:
    p = tmp / "app.desktop"
    p.write_text("[Desktop Entry]\nName=App\nType=Application\n" + body)
    return p


@pytest.fixture
def sway(monkeypatch: pytest.MonkeyPatch) -> set[str]:
    monkeypatch.setenv("XDG_CURRENT_DESKTOP", "sway")
    return x.get_current_desktops()


def test_only_lower(tmp_path, sway):
    assert x.parse_desktop_file(mk(tmp_path, "OnlyShowIn=sway;\n"), sway) is not None


def test_only_upper(tmp_path, sway):
    assert x.parse_desktop_file(mk(tmp_path, "OnlyShowIn=SWAY;\n"), sway) is not None


def test_only_mixed_list(tmp_path, sway):
    assert x.parse_desktop_file(mk(tmp_path, "OnlyShowIn=GNOME;Sway;\n"), sway) is not None


def test_only_other(tmp_path, sway):
    assert x.parse_desktop_file(mk(tmp_path, "OnlyShowIn=GNOME;\n"), sway) is None


def test_not_lower(tmp_path, sway):
    assert x.parse_desktop_file(mk(tmp_path, "NotShowIn=sway;\n"), sway) is None


def test_not_other(tmp_path, sway):
    assert x.parse_desktop_file(mk(tmp_path, "NotShowIn=KDE;\n"), sway) is not None


def test_multi_desktop_env(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_CURRENT_DESKTOP", "wlroots:sway")
    cur = x.get_current_desktops()
    assert x.parse_desktop_file(mk(tmp_path, "OnlyShowIn=sway;\n"), cur) is not None
