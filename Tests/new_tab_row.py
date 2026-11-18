"""The New Tab row stands for the empty tab (Sources/Search/NewTabRow.swift).

Build first (`./build.sh`), then `python3 Tests/new_tab_row.py`. A hidden
probe in a world of its own, with the column, pinned rows, new tabs at the top
and the setting on, is checked for:
- the button makes an empty tab, drawn as the lit New Tab row, with no row of
  its own among the tabs;
- with only a pinned row beside it, ⌘W leaves it in front (upstream closed
  the window there);
- a page opened in it gets a row of its own, first under the New Tab row;
- the button again, then ⌘W with a page beside it: the empty tab goes and
  the page is in front;
- a tab dragged among the rows lands where it was let go, the empty tab
  being counted.
"""
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("new-tab-row")


def row(op=None, **f):
    out = sv.cmd({"do": "space", "action": "newtabrow", **({"op": op} if op else {}), **f})
    time.sleep(0.4)
    return out if not op else sv.cmd({"do": "space", "action": "newtabrow"})


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, **{"pins.list": True, "tabs.groups": False, "manifold.newTabRow": True})
        os.system(f"defaults write {sv.SUITE} tabs.newPlace top")
        sv.launch()
        page = sv.page("a")
        sv.cmd({"do": "pin", "id": page, "listed": True})
        time.sleep(0.5)
        # Only the pinned row is left, and whatever empty tab the probe began with.
        st = row("button")
        t.ok("the setting is on", st["on"], st)
        t.ok("the button: an empty tab in front, lit as the New Tab row", st["blank"] and st["lit"] == st["active"], st)
        t.ok("the empty tab has no row of its own", st["active"] not in st["rows"], st)
        blank = st["active"]

        st = row("close")
        t.ok("⌘W with only a pin beside it: the empty tab stays in front", st["active"] == blank and st["lit"] == blank, st)
        t.ok("and the window stays", not sv.cmd({"do": "split", "action": "state"}).get("closed", False), st)

        st = row("go", url=f"{sv.BASE}/b")
        time.sleep(0.8)
        st = row()
        t.ok("a page opened there: no longer the New Tab row", st["lit"] == "" and not st["blank"], st)
        t.ok("its row is first under the New Tab row", st["rows"][:1] == [blank], st)

        st = row("button")
        second = st["active"]
        t.ok("the button again: a new empty tab, lit", st["lit"] == second and second != blank, st)
        st = row("close")
        t.ok("⌘W with a page beside it: the empty tab goes", second not in st["rows"] and st["lit"] == "" and not st["blank"], st)

        c = sv.page("c"); d = sv.page("d")
        st = row("button")
        st = row()
        drawn = st["rows"]
        t.ok("rows drawn, the empty tab not among them", st["active"] not in drawn and len(drawn) >= 3, st)
        # Drag the last drawn row to the first drawn place.
        sv.cmd({"do": "space", "action": "picked", "op": "drag", "id": drawn[-1], "to": 0})
        time.sleep(0.5)
        st = row()
        t.ok("a row moved up among the drawn rows keeps the empty tab out of them", st["active"] not in st["rows"], st)
    finally:
        sv.finish()
        t.done()


if __name__ == "__main__":
    main()
