"""A tab's menu opened on one of several picked tabs acts on all of them
(Sources/Search/PickedActions.swift).

Build first (`./build.sh`), then `python3 Tests/picked_tabs.py`. A hidden
probe in a world of its own opens five pages, picks three with the column's
⌘-clicks (`split pick`) and plays the menu's items on one of them (`space
picked`). Checked:
- the menu's title counts them ("Pin 3 Tabs");
- Pin: all three pinned as rows, in the column's order; the others not;
- New Folder: one folder holding all three rows;
- Show as Square, then Unpin: all three, in their order;
- Mute and Duplicate: all three;
- Move to Space: all three in the other space, the rest here;
- Move to New Window: one new window holding all three;
- a drag of one carries all three, in their order; carried onto the pinned
  rows, all three are pinned there, then go into a new folder together;
  carried among the folders and back across the line, all of them go;
- with nothing picked, an item acts on its own tab alone.
"""
import json
import os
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


def folders():
    path = f"{sv.SUPPORT}/pin-folders.json"
    data = json.load(open(path)) if os.path.exists(path) else {}
    return [f for v in data.values() for f in v]


def pins():
    path = f"{sv.SUPPORT}/pins.json"
    data = json.load(open(path)) if os.path.exists(path) else {}
    return [p for key, v in data.items() if not key.startswith("shared") for p in v]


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
        t.ok("the menu says Pin 3 Tabs", out["title"] == "Pin 3 Tabs", out)
        st = state()
        t.ok("Pin: all three pinned", names(st, st["pins"]) == ["b", "c", "e"], names(st, st["pins"]))
        t.ok("Pin: as rows", sorted(st["listed"]) == sorted([b, c, e]), st["listed"])

        act("folder", b)
        time.sleep(0.5)
        made = folders()
        inside = [p["home"].rsplit("/", 1)[-1] for p in pins() if made and p.get("folder") == made[0]["id"]]
        t.ok("New Folder: one folder holding all three, in order", len(made) == 1 and inside == ["b", "c", "e"], (made, inside))

        act("row", e)
        st = state()
        t.ok("Show as Square: all three squares", st["listed"] == [] and len(st["pins"]) == 3, st["listed"])
        act("unpin", b)
        st = state()
        t.ok("Unpin: none pinned", st["pins"] == [], st["pins"])
        t.ok("Unpin: back in their order", row(st)[:3] == ["b", "c", "e"], row(st))

        act("mute", b)
        muted = sorted(x["url"].rsplit("/", 1)[-1] for x in sv.cmd({"do": "tabs"})["tabs"] if x.get("muted"))
        st = state()
        t.ok("Mute: all three muted, the others not", muted == ["b", "c", "e"], muted)

        before = len(st["tabs"])
        act("duplicate", c)
        st = state()
        t.ok("Duplicate: three more tabs", len(st["tabs"]) == before + 3, (before, len(st["tabs"])))
        t.ok("Duplicate: of b, c and e", sorted(row(st)).count("b") == 2 and row(st).count("c") == 2 and row(st).count("e") == 2, row(st))

        # A drag of one carries the three, as upstream's does.
        sv.finish()

        ids = fresh()
        b, c, e = ids["b"], ids["c"], ids["e"]
        pick(b, c, e)
        st = state()
        last = len(st["displayedIDs"]) - 1
        act("drag", b, to=last)
        st = state()
        t.ok("a drag carries all three, in their order, to the end", row(st)[-3:] == ["b", "c", "e"], row(st))

        sv.cmd({"do": "space", "action": "new", "name": "Elsewhere"})
        sv.cmd({"do": "space", "action": "go", "index": 1})
        time.sleep(0.8)
        pick(b, c, e)
        act("space", e, index=2)
        time.sleep(0.8)
        here = row(state())
        t.ok("Move to Space: none of the three left here", not any(n in here for n in "bce"), here)
        sv.cmd({"do": "space", "action": "go", "index": 2})
        time.sleep(0.8)
        there = row(state())
        t.ok("Move to Space: all three there", all(n in there for n in "bce"), there)
        sv.cmd({"do": "space", "action": "go", "index": 1})
        time.sleep(0.8)

        st = state()
        a, d = ids["a"], ids["d"]
        pick(a, d)
        act("window", d)
        time.sleep(1)
        windows = sv.cmd({"do": "space", "action": "shared"})["windows"]
        t.ok("Move to New Window: one new window", len(windows) == 2, len(windows))
        holding = [w for w in windows if a in w["tabs"] and d in w["tabs"]]
        t.ok("Move to New Window: both in it", len(holding) == 1, [w["tabs"] for w in windows])

        sv.finish()
        # Carried across the line onto the pinned rows, then among them.
        ids = fresh()
        b, c, e = ids["b"], ids["c"], ids["e"]
        pick(b, c, e)
        act("land", c, onto="listed", at=0)
        st = state()
        t.ok("carried onto the rows: all three pinned as rows, in order",
             names(st, st["listed"]) == ["b", "c", "e"], names(st, st["listed"]))
        act("folder", b)
        time.sleep(0.5)
        made = folders()
        inside = [p["home"].rsplit("/", 1)[-1] for p in pins() if made and p.get("folder") == made[0]["id"]]
        t.ok("then New Folder: all three in it", inside == ["b", "c", "e"], inside)
        sv.cmd({"do": "split", "action": "select", "id": ids["a"]})
        pick(ids["a"], ids["d"])
        act("folder", ids["a"])
        time.sleep(0.5)
        second = [f for f in folders() if f["id"] != made[0]["id"]]
        inside = [p["home"].rsplit("/", 1)[-1] for p in pins() if second and p.get("folder") == second[0]["id"]]
        t.ok("New Folder on tabs not yet pinned: both pinned into it", inside == ["a", "d"], inside)
        pick(b, e)
        sv.cmd({"do": "space", "action": "picked", "op": "place", "id": e, "folder": second[0]["id"]})
        time.sleep(0.6)
        inside = [p["home"].rsplit("/", 1)[-1] for p in pins() if p.get("folder") == second[0]["id"]]
        t.ok("two rows carried into another folder: both go, in order", sorted(inside) == ["a", "b", "d", "e"] and inside.index("b") < inside.index("e"), inside)
        pick(b, e)
        act("land", b, onto="loose", at=0)
        st = state()
        t.ok("carried back across the line: both unpinned, in order",
             b not in st["pins"] and e not in st["pins"] and row(st).index("b") < row(st).index("e"), (names(st, st["pins"]), row(st)))
        sv.finish()

        ids = fresh()
        out = act("pin", ids["c"])
        t.ok("nothing picked: the menu says Pin", out["title"] == "Pin", out)
        st = state()
        t.ok("nothing picked: only that tab pinned", names(st, st["pins"]) == ["c"], names(st, st["pins"]))
    finally:
        sv.finish()
        t.done()


if __name__ == "__main__":
    main()
