#!/usr/bin/env python3
"""A pin drawn as a row closes on the second middle click (Fork/README.md).

Build first (`./build.sh`), then `python3 Tests/pin_row_close.py`. A pin's
first close puts it down; a second one, on the pin put down, closes it
(Browser.closeTab). The squares did both, but pins drawn as rows (Settings ›
Pins as rows) called the close that only puts down, so a pin asleep or put
down could not be closed from its row. A hidden probe in a world of its own,
with pins as rows, pins a page and middle-clicks its row. Checked:
- the first middle click puts the pin down: asleep, still pinned;
- the second closes it: the pin is gone;
- the other tab is left open.
The row's cross calls the same close as its middle button.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("pin-row-close")


def st(): return sv.sp("state")
def row(id): return next((x for x in st()["tabs"] if x["id"] == id), None)


def middle_on_pin(pin):
    """Middle-clicks down the column until a click lands on the pin's row:
    the first click that changes it. None if none does."""
    before = row(pin)
    for y in range(40, 400, 6):
        try:
            sv.cmd({"do": "hit", "x": 90, "y": y, "middle": True})
        except RuntimeError:
            continue
        time.sleep(0.3)
        now = row(pin)
        if now != before: return y
    return None


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, **{"pins.list": True, "layout.cards": False})
        sv.launch()
        pin = sv.page("pinme")
        sv.cmd({"do": "pin", "id": pin, "listed": True}); time.sleep(0.6)
        other = sv.page("other"); time.sleep(0.6)
        t.ok("the pin is listed as a row, and awake", row(pin) and row(pin)["asleep"] is False, row(pin))

        y = middle_on_pin(pin)
        r = row(pin)
        t.ok("a middle click on its row puts it down: asleep, still there", y is not None and r and r["asleep"] is True, (y, r))
        if y is not None:
            sv.cmd({"do": "hit", "x": 90, "y": y, "middle": True}); time.sleep(0.6)
            t.ok("a second middle click closes it", row(pin) is None, row(pin))
        t.ok("…and the other tab stays open", row(other) is not None, [x["url"] for x in st()["tabs"]])
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
