"""Each window opens on a new tab at launch (Sources/Search/ManifoldLaunch.swift).

Build first (`./build.sh`), then `python3 Tests/launch_blank.py`. A hidden probe
in a world of its own, with Open on a new tab on and new tabs at the top, gets
three tabs, one of them pinned as a row, the last in front, and is relaunched.
Checked: an empty tab is in front, first among the tabs, every other tab is
asleep (nothing loaded), and none is lost; then, with the switch off, the tab
last in front is in front again, as upstream does.
"""
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("launch-blank")


def tabs():
    return sv.cmd({"do": "tabs"})["tabs"]


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=True, **{"pins.list": True, "manifold.launchBlank": True})
        os.system(f"defaults write {sv.SUITE} tabs.newPlace top")
        sv.launch()
        ids = []
        for page in ("long", "tall", "asker"):
            sv.cmd({"do": "bookmark", "url": f"{sv.BASE}/{page}", "new": True})
            time.sleep(0.6)
            ids.append(next(x for x in tabs() if x.get("active"))["id"])
        sv.cmd({"do": "pin", "id": ids[0], "listed": True})
        sv.cmd({"do": "select", "id": ids[2]})
        time.sleep(0.5)
        sv.quit()
        time.sleep(1)
        sv.launch()
        time.sleep(1)
        now = tabs()
        front = [x for x in now if x["active"]]
        t.ok("an empty tab in front", len(front) == 1 and not front[0]["url"], front)
        # The row: the pinned row, then the tabs. The new one first among those.
        t.ok("first among the tabs, after the pinned row", len(now) > 1 and now[1]["active"],
             [(x["title"], x["active"]) for x in now])
        t.ok("every other tab asleep", all(x["asleep"] for x in now if x["url"]), [(x["title"], x["asleep"]) for x in now])
        t.ok("none lost", sorted(x["title"] for x in now if x["url"]) == ["asker", "long", "tall"], [x["title"] for x in now])

        # With a page in front this time: off, that page comes back in front.
        tall = next(x for x in now if x["title"] == "tall")
        sv.cmd({"do": "select", "id": tall["id"]})
        time.sleep(0.5)
        os.system(f"defaults write {sv.SUITE} manifold.launchBlank -bool false")
        sv.quit()
        time.sleep(1)
        sv.launch()
        time.sleep(1)
        front = [x for x in tabs() if x["active"]]
        t.ok("switched off, the tab last in front is in front", front and front[0]["title"] == "tall",
             [x["title"] for x in front])
    finally:
        t.done()
        sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
