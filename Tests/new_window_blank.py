#!/usr/bin/env python3
"""⌘N opens on a new tab with one page in every window (Sources/Search/ManifoldLaunch.swift).

Build first (`./build.sh`), then `python3 Tests/new_window_blank.py`. A hidden
probe in a world of its own, with One page in every window and Open on a new
tab on, shows a page in its window (a call, say) and opens a second window
with ⌘N. Checked:
- the new window is on the space's empty tab, not on that page;
- the row has one empty tab, not a second one;
- the page stays live in the first window, which still shows it, and no
  picture of it stands in there;
- with no empty tab in the row, the new window on a new one;
and with Open on a new tab off, upstream's join: the new window on the page.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("new-window-blank")


def shared():
    return sv.cmd({"do": "space", "action": "shared"})["windows"]


def wait(check, within=8):
    for _ in range(int(within / 0.2)):
        if check(): return True
        time.sleep(0.2)
    return check()


def blanks(window):
    return [x["id"] for x in sv.cmd({"do": "tabs", "window": window})["tabs"] if not x.get("url")]


def second_window(meet):
    sv.cmd({"do": "select", "id": meet, "window": 1})
    wait(lambda: shared()[0]["active"] == meet[:8] and meet[:8] in shared()[0]["live"])
    sv.cmd({"do": "windows", "action": "new"})
    wait(lambda: len(shared()) == 2 and shared()[1]["tabs"])
    time.sleep(1)
    return shared()


def main():
    t = sv.T()
    try:
        sv.setup(**{"manifold.sharedPages": True, "spaces": True, "manifold.launchBlank": True})
        sv.launch()
        meet = sv.page("meet")
        w = second_window(meet)
        t.ok("two windows on one row", len(w) == 2 and w[0]["tabs"] == w[1]["tabs"], w)
        t.ok("⌘N's window is on the empty tab, not the page", w[1]["active"] != meet[:8] and w[1]["active"] in [b[:8] for b in blanks(2)], w)
        t.ok("…one empty tab in the row, not two", len(blanks(1)) == 1, blanks(1))
        t.ok("the first window still shows the page", w[0]["active"] == meet[:8], w)
        t.ok("…live there, not as a picture", meet[:8] in w[0]["live"] and w[0]["pictures"] == 0, w)

        # No empty tab in the row (the launch's went to a page): a new one.
        sv.setup(**{"manifold.sharedPages": True, "spaces": True, "manifold.launchBlank": True})
        sv.launch()
        for b in blanks(1): sv.cmd({"do": "go", "id": b, "url": f"{sv.BASE}/was-blank"})
        wait(lambda: not blanks(1))
        meet = sv.page("meet")
        w = second_window(meet)
        t.ok("with no empty tab in the row, ⌘N's window on a new one", len(blanks(2)) == 1 and w[1]["active"] == blanks(2)[0][:8], (w, blanks(2)))
        t.ok("…and the first window still on the page, live", w[0]["active"] == meet[:8] and meet[:8] in w[0]["live"], w)

        # Off: upstream's join, on the tab in front of the first window.
        sv.setup(**{"manifold.sharedPages": True, "spaces": True, "manifold.launchBlank": False})
        sv.launch()
        meet = sv.page("meet")
        w = second_window(meet)
        t.ok("Open on a new tab off: ⌘N's window on the first window's tab, as upstream joins",
             len(w) == 2 and w[1]["active"] == meet[:8], w)
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
