#!/usr/bin/env python3
"""When tabs sleep to relieve memory is chosen (Sources/Search/MemorySleep.swift).

Build first (`./build.sh`), then `python3 Tests/memory_sleep.py`. Upstream
cuts the tabs' wait when macOS says memory is short: to five minutes at a
warning, to nothing when it is critical. A hidden probe in a world of its own,
with tabs sleeping after two hours, leaves pages behind another, some as if
ten minutes ago, and plays macOS's word. Checked:
- Never: neither a warning nor critical memory puts a tab to sleep;
- When critical: a warning leaves the tabs awake, critical memory puts them
  to sleep;
- unset, as in upstream's tests, and At a warning: a warning puts to sleep a
  tab away ten minutes and leaves one just left, and critical memory puts
  that one to sleep too;
- the tab in front stays awake throughout.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("memory-sleep")


def asleep(tab):
    return next(x for x in sv.sp("state")["tabs"] if x["id"] == tab).get("asleep")


def wait(check, within=8):
    for _ in range(int(within / 0.2)):
        if check(): return True
        time.sleep(0.2)
    return check()


def memory(**kw):
    return sv.cmd({"do": "space", "action": "memory", **kw})


def main():
    t = sv.T()
    try:
        sv.setup(**{"tabs.sleep": True})
        subprocess.run(["defaults", "write", sv.SUITE, "tabs.sleep.pace", "later"])
        sv.launch()
        old = sv.page("old")
        other = sv.page("other")
        front = sv.page("front")
        sv.sp("select", id=front)
        time.sleep(0.8)
        def age(tab, seconds): sv.cmd({"do": "split", "action": "age", "id": tab, "seconds": seconds})
        age(old, 600)
        age(other, 600)

        t.ok("unset, the choice is upstream's: at a warning", memory(choice=None)["choice"] == "warning", memory())

        memory(choice="never", critical=False)
        time.sleep(3)
        t.ok("Never: a warning leaves a tab away ten minutes awake", asleep(old) is False, asleep(old))
        memory(critical=True)
        time.sleep(3)
        t.ok("Never: critical memory leaves it awake too", asleep(old) is False and asleep(other) is False, (asleep(old), asleep(other)))

        memory(choice="critical", critical=False)
        time.sleep(3)
        t.ok("When critical: a warning leaves the tabs awake", asleep(old) is False and asleep(other) is False, (asleep(old), asleep(other)))
        memory(critical=True)
        t.ok("When critical: critical memory puts them to sleep",
             wait(lambda: asleep(old) is True and asleep(other) is True), (asleep(old), asleep(other)))

        # Two more behind the one in front: one left ten minutes ago, one just now.
        long = sv.page("long")
        fresh = sv.page("fresh")
        sv.sp("select", id=front)
        time.sleep(0.8)
        age(long, 600)
        age(fresh, 20)
        memory(choice=None, critical=False)
        t.ok("At a warning (unset): a tab away ten minutes sleeps", wait(lambda: asleep(long) is True), asleep(long))
        t.ok("…and one just left stays awake", asleep(fresh) is False, asleep(fresh))
        memory(choice="warning", critical=True)
        t.ok("At a warning: critical memory puts that one to sleep too", wait(lambda: asleep(fresh) is True), asleep(fresh))
        t.ok("the tab in front stays awake throughout", asleep(front) is False, asleep(front))
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
