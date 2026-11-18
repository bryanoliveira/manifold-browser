"""Tab groups made folders of pinned rows (Sources/Search/GroupToFolder.swift).

Build first (`./build.sh`), then `python3 Tests/group_to_folder.py`. A hidden
probe in a world of its own starts with three tab groups, one folded, and two
tabs in none, as a Zen space brought over before pinned rows were on, and is
checked for:
- Pin Group as Folder: the group gone, a folder of its name among the pinned
  rows, folded as the group was, its tabs pinned as rows in it, in order;
- nothing closed: the same pages, the tabs in no group left as they were;
- Pin Every Group as a Folder: every group a folder, in the groups' order;
- all of it still so after a relaunch.
"""
import json
import os
import sys
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("group-to-folder")
GROUPS = [("Admin", False, 3), ("Papers", True, 2), ("Music", False, 2)]


def world():
    os.makedirs(sv.SUPPORT, exist_ok=True)
    groups, tabs = [], []
    for name, folded, count in GROUPS:
        gid = str(uuid.uuid4()).upper()
        groups.append({"id": gid, "name": name, "collapsed": folded})
        tabs += [{"url": f"https://example.com/{name}/{i}", "title": f"{name} {i}", "muted": False, "groupID": gid}
                 for i in range(count)]
    tabs += [{"url": f"https://example.com/loose/{i}", "title": f"Loose {i}", "muted": False} for i in range(2)]
    Path(f"{sv.SUPPORT}/session.json").write_text(json.dumps({"tabs": tabs, "active": 0, "groups": groups}))


def pins():
    path = f"{sv.SUPPORT}/pins.json"
    data = json.load(open(path)) if os.path.exists(path) else {}
    return [p for key, v in data.items() if not key.startswith("shared") for p in v]


def folders():
    path = f"{sv.SUPPORT}/pin-folders.json"
    data = json.load(open(path)) if os.path.exists(path) else {}
    return [f for v in data.values() for f in v]


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, **{"tabs.groups": True, "pins.list": True, "pins.folders": True})
        world()
        sv.launch()
        before = sorted(x["url"] for x in sv.cmd({"do": "tabs"})["tabs"] if x["url"])
        out = sv.cmd({"do": "space", "action": "pingroup", "name": "Papers"})
        t.ok("Papers is a folder, not a group", "Papers" in out["folders"] and "Papers" not in out["groups"], out)
        time.sleep(0.5)
        made = next((f for f in folders() if f["name"] == "Papers"), {})
        t.ok("folded as the group was", made.get("collapsed") is True, made)
        rows = [p for p in pins() if p.get("folder") == made.get("id")]
        t.ok("its tabs pinned as rows in it, in order",
             [p["home"] for p in rows] == [f"https://example.com/Papers/{i}" for i in range(2)] and all(p.get("listed") for p in rows), rows)
        after = sorted(x["url"] for x in sv.cmd({"do": "tabs"})["tabs"] if x["url"])
        t.ok("nothing closed", after == before, (len(before), len(after)))

        out = sv.cmd({"do": "space", "action": "pingroup", "name": "all"})
        t.ok("every group a folder", out["groups"] == [] and sorted(out["folders"]) == ["Admin", "Music", "Papers"], out)
        loose = [x for x in sv.cmd({"do": "tabs"})["tabs"] if x["url"] and "/loose/" in x["url"]]
        t.ok("the tabs in no group are as they were", len(loose) == 2, loose)

        sv.quit()
        time.sleep(1)
        sv.launch()
        names = sorted(f["name"] for f in folders())
        t.ok("after a relaunch, the folders are there", names == ["Admin", "Music", "Papers"], names)
        t.ok("and their seven rows", len([p for p in pins() if p.get("folder")]) == 7, pins())
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
