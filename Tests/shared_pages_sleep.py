#!/usr/bin/env python3
"""Sleep with one page in every window (Sources/Search/SharedPages.swift).

Build first (`./build.sh`), then `python3 Tests/shared_pages_sleep.py`. A
hidden probe in a world of its own, with One page in every window on and tabs
sleeping after 20 seconds away (`sleep.after`), checks that closing a window
counts as the moment its page was last seen. The page stays with the space,
in the other window. Before, its clock read from when it was picked, so a
page looked at for hours slept in the other window within seconds of closing
the one that showed it.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("shared-pages-sleep")
AFTER = 20


def shared():
    return sv.cmd({"do": "space", "action": "shared"})["windows"]


def asleep(tab):
    row = next((x for x in sv.cmd({"do": "tabs", "window": 1})["tabs"] if x["id"].startswith(tab)), {})
    return row.get("asleep")


def wait(check, within=8):
    for _ in range(int(within / 0.2)):
        if check(): return True
        time.sleep(0.2)
    return check()


def main():
    t = sv.T()
    try:
        sv.setup(**{"manifold.sharedPages": True, "spaces": True, "tabs.sleep": True})
        subprocess.run(["defaults", "write", sv.SUITE, "sleep.after", "-float", str(AFTER)])
        sv.launch()
        a = sv.page("a")
        b = sv.page("b")
        sv.cmd({"do": "windows", "action": "new"})
        wait(lambda: len(shared()) == 2 and b[:8] in shared()[1]["tabs"])
        # Window 2 shows b, window 1 shows a.
        sv.cmd({"do": "windows", "action": "front", "n": 2})
        sv.cmd({"do": "select", "id": b, "window": 2})
        sv.cmd({"do": "select", "id": a, "window": 1})
        wait(lambda: shared()[1]["active"] == b[:8] and shared()[0]["active"] == a[:8])
        t.ok("window 2 shows b, window 1 shows a",
             shared()[1]["active"] == b[:8] and shared()[0]["active"] == a[:8], shared())
        # As if b had been picked ten minutes ago and looked at since.
        sv.cmd({"do": "split", "action": "age", "id": b, "seconds": 600, "window": 2})
        sv.cmd({"do": "windows", "action": "close", "n": 2})
        wait(lambda: len(shared()) == 1)
        t.ok("window 2 closed, b still with the space", len(shared()) == 1 and b[:8] in shared()[0]["tabs"], shared())
        time.sleep(AFTER / 2)
        t.ok("half the wait later, b is awake: seen until its window closed", asleep(b) is False, asleep(b))
        t.ok("past the wait, b sleeps as any tab does", wait(lambda: asleep(b) is True, within=AFTER + 10), asleep(b))
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
