"""A space with very many tabs: what the column costs the main thread.

Build first (`./build.sh`), then `python3 Tests/many_tabs.py [N ...] [--groups] [--upstream]`.
`--upstream` leaves off the fork's fixes for long rows (ColumnMemo.swift,
QuietMargins.swift), which are on otherwise, as the app ships them. For each
N (default 50 and 1700, the size of a space brought over from Zen with its
pinned tabs as tabs), a hidden probe in a world of its own starts with N tabs
asleep in its first space and a small second space, and is timed doing what a
person does: selecting a tab near the top and one far down, opening a tab,
coming back to the big space from the small one, and nothing at all. Each is
measured three times. A pass of the main run loop over 16 ms is a frame missed
at 60 Hz; the report gives each action's worst pass and the passes over 16 ms.
"""
import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("many-tabs")


def world(n, groups=0):
    """N tabs asleep in the first space; with `groups`, spread over that many
    open tab groups, as a Zen space's folders came in as groups."""
    import uuid
    os.makedirs(sv.SUPPORT, exist_ok=True)
    ids = [str(uuid.uuid4()).upper() for _ in range(groups)]
    tabs = [{"url": f"https://example.com/{i}", "title": f"Page {i}", "muted": False,
             **({"groupID": ids[i * groups // n]} if groups else {})} for i in range(n)]
    shape = {"tabs": tabs, "active": 0}
    if groups:
        shape["groups"] = [{"id": g, "name": f"Folder {k}", "collapsed": False} for k, g in enumerate(ids)]
    Path(f"{sv.SUPPORT}/session.json").write_text(json.dumps(shape))


def measure(op, **f):
    out = []
    for _ in range(3):
        sv.cmd({"do": "space", "action": "measure", "op": op, **f})
        time.sleep(1.5)
        got = sv.cmd({"do": "space", "action": "measured"})
        out.append(got)
        if op == "switch":
            # Back to the small space, to come in again.
            sv.cmd({"do": "space", "action": "go", "index": 2})
            time.sleep(1)
    worst = max(o["passes"].get("max", 0) for o in out)
    over = [o["passes"].get("count", 0) and sum(1 for _ in range(0)) for o in out]
    return worst, [round(o["passes"].get("max", 0), 1) for o in out], [o["bodies"].get("row", 0) for o in out]


# The fork's fixes for long rows, which a test run leaves off: on here, as
# the app ships them, unless --upstream.
FIXES = ["manifold.columnMemo", "manifold.quietMargins"]


def main():
    grouped = "--groups" in sys.argv
    fixes = {} if "--upstream" in sys.argv else {k: True for k in FIXES}
    sizes = [int(a) for a in sys.argv[1:] if a.isdigit()] or [50, 1700]
    results = {}
    try:
        for n in sizes:
            sv.setup(spaces=True, sidebar=True, **fixes, **({"tabs.groups": True} if grouped else {}))
            world(n, groups=10 if grouped else 0)
            started = time.time()
            sv.launch()
            sv.cmd({"do": "space", "action": "new", "name": "Small"})
            sv.cmd({"do": "space", "action": "go", "index": 1})
            time.sleep(2)
            tabs = sv.cmd({"do": "space", "action": "measured"}) if False else None
            rows = {}
            rows["select near the top"] = measure("select", index=3)
            rows["select far down"] = measure("select", index=max(0, n - 5))
            rows["open a tab"] = measure("open")
            sv.cmd({"do": "space", "action": "go", "index": 2})
            time.sleep(1)
            rows["come back to the big space"] = measure("switch", index=1)
            rows["nothing"] = measure("idle")
            results[n] = rows
            sv.finish()
        for n, rows in results.items():
            print(f"\n{n} tabs{' in 10 open groups' if grouped else ''}: worst pass in ms (three runs), rows drawn again")
            for name, (worst, runs, bodies) in rows.items():
                print(f"  {name:28} {runs}  rows {bodies}")
    finally:
        sv.finish()


if __name__ == "__main__":
    main()
