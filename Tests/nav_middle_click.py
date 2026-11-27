#!/usr/bin/env python3
"""The middle button on Back or Forward opens that page in a new tab
(Sources/Search/NavMiddleClick.swift).

Build first (`./build.sh`), then `python3 Tests/nav_middle_click.py`. A hidden
probe in a world of its own opens a page, goes on to a second in the same
tab, and checks, with the window's own Back and Forward buttons:
- the middle button on Back: the first page in a new tab, the tab in front
  still on the second;
- a ⌘-click on Back: the same;
- back on the first page, the middle button on Forward: the second page in a
  new tab.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("nav-middle-click")


def state():
    return sv.sp("state")


def ends(st):
    return [x["url"].rsplit("/", 1)[-1] for x in st["tabs"] if not x.get("bench")]


def wait(check, within=6):
    for _ in range(int(within / 0.2)):
        if check(): return True
        time.sleep(0.2)
    return check()


def press(back, **how):
    spot = sv.cmd({"do": "space", "action": "nav-middle", "back": back})
    if not spot.get("found"): return spot
    return sv.cmd({"do": "hit", "x": spot["x"], "y": spot["y"], **how})


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        tab = sv.page("first")
        sv.cmd({"do": "go", "id": tab, "url": f"{sv.BASE}/second"})
        wait(lambda: sv.ev(tab, "location.pathname") == "/second" and sv.ev(tab, "history.length") == 2)
        before = state()
        t.ok("one tab, on the second page", ends(before).count("second") == 1 and before["activeID"] == tab, ends(before))

        m = press(True, middle=True)
        t.ok("the middle button on Back is caught", m.get("caught") is True, m)
        after = state()
        t.ok("…the first page in a new tab", wait(lambda: ends(state()).count("first") == 1), ends(state()))
        t.ok("…behind the tab in front, still on the second", after["activeID"] == tab and sv.ev(tab, "location.pathname") == "/second",
             (after["activeID"], tab))

        c = press(True, click=True, command=True)
        t.ok("a ⌘-click on Back does the same", c.get("caught") is True and wait(lambda: ends(state()).count("first") == 2), (c, ends(state())))

        sv.ev(tab, "history.back()")
        wait(lambda: sv.ev(tab, "location.pathname") == "/first")
        f = press(False, middle=True)
        t.ok("back on the first, the middle button on Forward: the second in a new tab",
             f.get("caught") is True and wait(lambda: ends(state()).count("second") == 1 and ends(state()).count("first") == 3), (f, ends(state())))
        t.ok("…and the tab in front stays on the first", sv.ev(tab, "location.pathname") == "/first")
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
