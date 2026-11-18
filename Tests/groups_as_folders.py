"""Tab groups are folders (Sources/Search/GroupsAsFolders.swift), and rows in
folders sleep like other tabs (Sources/Search/FolderPinSleep.swift).

Build first (`./build.sh`), then `python3 Tests/groups_as_folders.py`. A hidden
probe in a world of its own starts with groups off as a setting of the fork's:
three groups in the first space, as a Zen import left them, and one made in a
second space. Then the setting is turned on and the probe relaunched. Checked:
- the first space's groups are folders, in order, folded as they were, with
  their tabs as rows; no group is left; the tabs in no group stay as they were;
- the second space is left as it is until it is on screen, then its group is
  a folder too;
- after another relaunch, still folders, and groups stay off;
- a row in a folder, opened and then left, sleeps; a pinned row outside any
  folder stays awake, as upstream keeps pins.
"""
import json
import os
import subprocess
import sys
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("groups-as-folders")
GROUPS = [("Admin", False, 3), ("Papers", True, 2), ("Music", False, 2)]


def world():
    os.makedirs(sv.SUPPORT, exist_ok=True)
    groups, tabs = [], []
    for name, folded, count in GROUPS:
        gid = str(uuid.uuid4()).upper()
        groups.append({"id": gid, "name": name, "collapsed": folded})
        tabs += [{"url": f"{sv.BASE}/{name}-{i}", "title": f"{name} {i}", "muted": False, "groupID": gid}
                 for i in range(count)]
    tabs += [{"url": f"{sv.BASE}/loose-{i}", "title": f"Loose {i}", "muted": False} for i in range(2)]
    Path(f"{sv.SUPPORT}/session.json").write_text(json.dumps({"tabs": tabs, "active": 0, "groups": groups}))


def setting(on):
    subprocess.run(["defaults", "write", sv.SUITE, "manifold.groupsAreFolders", "-bool", "true" if on else "false"])
    subprocess.run(["defaults", "write", sv.SUITE, "manifold.folderPinsSleep", "-bool", "true" if on else "false"])


def pins():
    path = f"{sv.SUPPORT}/pins.json"
    data = json.load(open(path)) if os.path.exists(path) else {}
    return [p for key, v in data.items() if not key.startswith("shared") for p in v]


def folders():
    path = f"{sv.SUPPORT}/pin-folders.json"
    data = json.load(open(path)) if os.path.exists(path) else {}
    return [f for v in data.values() for f in v]


def status():
    return sv.cmd({"do": "space", "action": "pingroup", "name": ""})


def tab_id(path):
    return next(x["id"] for x in sv.cmd({"do": "tabs"})["tabs"] if x["url"].endswith(path))


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, spaces=True, **{"pins.list": True, "pins.folders": True})
        setting(False)
        world()
        sv.launch()
        t.ok("setting off: three groups", sorted(status()["groups"]) == ["Admin", "Music", "Papers"], status())
        sv.cmd({"do": "space", "action": "new", "name": "Elsewhere"})
        sv.cmd({"do": "space", "action": "go", "index": 2}); time.sleep(0.8)
        second = sv.page("second-0"); sv.page("second-1")
        sv.cmd({"do": "group", "id": second, "new": True, "name": "Second"})
        time.sleep(0.4)
        t.ok("a group in the second space", status()["groups"] == ["Second"], status())
        sv.cmd({"do": "space", "action": "go", "index": 1}); time.sleep(0.8)
        sv.quit(); time.sleep(1)

        setting(True)
        sv.launch(); time.sleep(1)
        st = status()
        t.ok("setting on: no group left in the first space", st["groups"] == [], st)
        t.ok("its groups are folders, in order", [f["name"] for f in folders()] == ["Admin", "Papers", "Music"], folders())
        papers = next((f for f in folders() if f["name"] == "Papers"), {})
        t.ok("folded as the group was", papers.get("collapsed") is True, papers)
        rows = [p for p in pins() if p.get("folder")]
        t.ok("their seven tabs are rows in them", len(rows) == 7 and all(p.get("listed") for p in rows), rows)
        loose = [x for x in sv.cmd({"do": "tabs"})["tabs"] if "/loose-" in x["url"]]
        t.ok("the tabs in no group are as they were", len(loose) == 2, loose)
        t.ok("the second space waits until it is on screen", "Second" not in [f["name"] for f in folders()], folders())

        sv.cmd({"do": "space", "action": "go", "index": 2}); time.sleep(1)
        t.ok("on screen, its group is a folder too", "Second" in [f["name"] for f in folders()] and status()["groups"] == [], (folders(), status()))
        sv.cmd({"do": "space", "action": "go", "index": 1}); time.sleep(0.8)

        sv.quit(); time.sleep(1)
        sv.launch(); time.sleep(1)
        t.ok("after a relaunch, still folders", sorted(f["name"] for f in folders()) == ["Admin", "Music", "Papers", "Second"], folders())
        t.ok("and no group", status()["groups"] == [], status())

        # Sleep: a row in a folder opened, then left; a row outside folders the same.
        inside = tab_id("/Admin-0")
        sv.cmd({"do": "select", "id": inside}); time.sleep(1.2)
        outside = sv.page("top-row")
        sv.cmd({"do": "pin", "id": outside, "listed": True}); time.sleep(0.4)
        sv.cmd({"do": "select", "id": tab_id("/loose-0")}); time.sleep(1.2)
        out = sv.cmd({"do": "sleep", "id": inside}); time.sleep(0.4)
        t.ok("a row in a folder, left, sleeps", out.get("asleep") is True, out)
        out = sv.cmd({"do": "sleep", "id": outside}); time.sleep(0.4)
        t.ok("a pinned row outside any folder stays awake", out.get("asleep") is False and "pinned" in str(out.get("said")), out)
    finally:
        sv.finish()
        t.done()


if __name__ == "__main__":
    main()
