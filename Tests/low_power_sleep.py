#!/usr/bin/env python3
"""Tabs' wait in Low Power Mode on its own switch (Sources/Search/LowPowerSleep.swift).

Build first (`./build.sh`), then `python3 Tests/low_power_sleep.py`. A hidden
probe in a world of its own, with Save power in Low Power Mode on and the
Normal pace (half an hour), plays Low Power Mode and checks the wait:
- the switch unset, as in upstream's tests: ten minutes, upstream's rule;
- the switch off: half an hour, with motion still simpler;
- the switch on: ten minutes, and half an hour again out of Low Power Mode.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("low-power-sleep")
NORMAL, SOONER = 30 * 60, 10 * 60


def wait(**kw):
    return sv.cmd({"do": "space", "action": "sleep-wait", **kw})


def main():
    t = sv.T()
    try:
        sv.setup(**{"motion.light": True, "tabs.sleep": True})
        sv.launch()
        got = wait(lowPower=False)
        t.ok("out of Low Power Mode: half an hour", got.get("wait") == NORMAL, got)
        got = wait(lowPower=True, switch=None)
        t.ok("in Low Power Mode, the switch unset: ten minutes, as upstream", got.get("wait") == SOONER, got)
        got = wait(switch=False)
        t.ok("the switch off: half an hour", got.get("wait") == NORMAL, got)
        t.ok("…and motion still simpler", got.get("lightMotion") is True, got)
        got = wait(switch=True)
        t.ok("the switch on: ten minutes", got.get("wait") == SOONER, got)
        got = wait(lowPower=False)
        t.ok("out of Low Power Mode again: half an hour", got.get("wait") == NORMAL, got)
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
