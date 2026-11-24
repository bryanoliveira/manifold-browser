"""Several picked tabs, beyond upstream's menu for them
(Sources/Search/PickedActions.swift).

Build first (`./build.sh`), then `python3 Tests/picked_tabs.py`. A hidden
probe in a world of its own opens five pages and picks three with the
column's ⌘-clicks (`split pick`). Checked:
- the menu bar's Pin Tab says Pin 3 Tabs, pins all three as rows, in the
  column's order, and leaves the others;
- Unpin Tab: all three, back in their order;
- a drag of one carries all three, in their order;
- carried onto the pinned rows, all three are pinned there, in order; carried
  back across the line, all of them go, in order;
- with nothing picked, Pin Tab pins its own tab alone.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("picked-tabs")


def state(): return sv.sp("state")
def pick(*ids): return sv.sp("pick", ids=list(ids))
def act(op, on, **f):
    out = sv.cmd({"do": "space", "action": "picked", "op": op, "id": on, **f})
    time.sleep(0.6)
    return out
def names(st, ids): return [sv.url(st, i).rsplit("/", 1)[-1] for i in ids]
def row(st): return [x["url"].rsplit("/", 1)[-1] for x in st["tabs"] if x["url"]]


def fresh():
    sv.setup(sidebar=True, spaces=True, **{"tabs.groups": False, "pins.list": True, "pins.folders": True})
    sv.launch()
    ids = {n: sv.page(n) for n in "abcde"}
    sv.sp("select", id=ids["a"])
    return ids


def main():
    t = sv.T()
    try:
        ids = fresh()
        b, c, e = ids["b"], ids["c"], ids["e"]
        st = pick(b, c, e)
        t.ok("b, c and e picked", sorted(st["selected"]) == sorted([b, c, e]), st["selected"])

        out = act("pin", c)
        t.ok("Pin Tab says Pin 3 Tabs", out["title"] == "Pin 3 Tabs", out)
        st = state()
        t.ok("Pin: all three pinned", names(st, st["pins"]) == ["b", "c", "e"], names(st, st["pins"]))
        t.ok("Pin: as rows", sorted(st["listed"]) == sorted([b, c, e]), st["listed"])
        act("unpin", b)
        st = state()
        t.ok("Unpin: none pinned", st["pins"] == [], st["pins"])
        t.ok("Unpin: back in their order", row(st)[:3] == ["b", "c", "e"], row(st))
        sv.finish()

        ids = fresh()
        b, c, e = ids["b"], ids["c"], ids["e"]
        pick(b, c, e)
        st = state()
        act("drag", b, to=len(st["displayedIDs"]) - 1)
        st = state()
        t.ok("a drag carries all three, in their order, to the end", row(st)[-3:] == ["b", "c", "e"], row(st))
        sv.finish()

        ids = fresh()
        b, c, e = ids["b"], ids["c"], ids["e"]
        pick(b, c, e)
        act("land", c, onto="listed", at=0)
        st = state()
        t.ok("carried onto the rows: all three pinned as rows, in order",
             names(st, st["listed"]) == ["b", "c", "e"], names(st, st["listed"]))
        pick(b, e)
        act("land", b, onto="loose", at=0)
        st = state()
        t.ok("carried back across the line: both unpinned, in order",
             b not in st["pins"] and e not in st["pins"] and row(st).index("b") < row(st).index("e"), (names(st, st["pins"]), row(st)))
        sv.finish()

        ids = fresh()
        out = act("pin", ids["c"])
        t.ok("nothing picked: Pin Tab says Pin", out["title"] == "Pin", out)
        st = state()
        t.ok("nothing picked: only that tab pinned", names(st, st["pins"]) == ["c"], names(st, st["pins"]))
    finally:
        sv.finish()
        t.done()


if __name__ == "__main__":
    main()
