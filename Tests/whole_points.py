#!/usr/bin/env python3
"""The column and the side panel are whole points wide (Fork/README.md).

Build first (`./build.sh`), then `python3 Tests/whole_points.py`. WebKit sizes a
page in whole points, so a page laid out 2,417.5 points wide is drawn 2,417
wide, and its last pixel shows the white ground under it: a white line down
the window's right side. A hidden probe in a world of its own, edge to edge,
with the column left at 264.5 points. Checked:
- the page starts and ends on whole points, at the column's width rounded,
  and reaches the window's right side;
- the page is drawn as wide as it is laid out (its width in CSS pixels, at
  its own size);
- held and dragged through widths with halves, the page's ends stay on whole
  points at every step;
- with a site in the side panel left at 400.5 points, the page still ends on
  a whole point.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("whole-points")


def whole(x): return abs(x - round(x)) < 0.01


def exact(): return sv.cmd({"do": "probe"}).get("activePageExact")


def write(key, value): subprocess.run(["defaults", "write", sv.SUITE, key, "-float", str(value)])


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, **{"layout.cards": False, "panel.sites": True})
        write("sidebar.width", 264.5)
        write("sidepanel.width", 400.5)
        sv.launch()
        a = sv.page("alpha")
        time.sleep(0.5)
        left, right, width = exact()
        t.ok("the page starts on a whole point, at the column's width rounded", left == 265, (left, right, width))
        t.ok("…and reaches the window's right side", right == width, (left, right, width))
        # At the page's own size (a test run zooms nothing), its CSS pixels are points.
        drawn = sv.cmd({"do": "eval", "id": a, "js": "visualViewport.width"})["value"]
        t.ok("the page is drawn as wide as it is laid out", abs(drawn - (right - left)) < 0.01, (drawn, right - left))

        steps = sv.cmd({"do": "edgetime", "from": 300.25, "to": 333.5, "steps": 12, "every": 0.05})["drawn"]
        bad = [s for s in steps if not (whole(s["minX"]) and whole(s["maxX"]))]
        t.ok("dragged through halves, the page's ends stay on whole points", steps and not bad, bad or steps)

        sv.cmd({"do": "sidepanel", "action": "site", "url": f"{sv.BASE}/panel"})
        time.sleep(1.2)
        shown = sv.cmd({"do": "sidepanel"})["shown"]
        left, right, width = exact()
        t.ok("with the side panel at 400.5, the page ends on a whole point", shown and whole(left) and whole(right)
             and right == width - 401 - 1, (shown, left, right, width))
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
