#!/usr/bin/env python3
"""Open tabs and pins for the iPhone, and its requests carried out
(Sources/Search/RemoteTabs.swift), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/remote_tabs.py`. A hidden probe
in a world of its own syncs through a folder of its own (removed afterwards),
and plays the iPhone by writing its requests file. Checked:
- this Mac's file lists its spaces, a tab of the space on screen, a tab of a
  space put aside, and a pin with its id;
- an iPhone's requests are carried out: a tab on screen closed, a tab of the
  space put aside closed, a tab of a space no window has opened closed in
  its file, the pin unpinned, a tab that isn't there answered "missing";
- the outcomes come back in the Mac's file, and the list no longer has them.

`--sample DIR` also copies the file the Mac wrote, before the requests, to
DIR/Manifold Sync/tabs/, for trying the iPhone's side on it.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("remote-tabs")
FIRST = "00000000-0000-0000-0000-000000000001"
SAVED = "5A7ED000-0000-4000-8000-000000000005"


def wait(check, within=45):
    end = time.time() + within
    while time.time() < end:
        got = check()
        if got: return got
        time.sleep(0.5)
    return check()


def main():
    sample = Path(sys.argv[sys.argv.index("--sample") + 1]) if "--sample" in sys.argv else None
    folder = Path(tempfile.mkdtemp(prefix="manifold-remote-"))
    root = folder / "Manifold Sync"
    t = sv.T()
    try:
        sv.setup(sidebar=True, spaces=True, **{"pins.list": True})
        subprocess.run(["defaults", "write", sv.SUITE, "sync.folder", str(folder)])
        # A space no window opens in this run: its tabs only in its file.
        Path(sv.SUPPORT).mkdir(parents=True, exist_ok=True)
        Path(f"{sv.SUPPORT}/spaces.json").write_text(json.dumps([
            {"id": FIRST, "name": "Home", "colour": 0}, {"id": SAVED, "name": "Saved", "colour": 1}]))
        Path(f"{sv.SUPPORT}/session-{SAVED}.json").write_text(json.dumps({"active": 0, "splits": [], "tabs": [
            {"url": f"{sv.BASE}/d", "title": "d", "muted": False}, {"url": f"{sv.BASE}/e", "title": "e", "muted": False}]}))
        sv.launch()
        a, b = sv.page("a"), sv.page("b")
        sv.cmd({"do": "pin", "id": a, "listed": True})
        sv.cmd({"do": "space", "action": "new", "name": "Two"})
        time.sleep(1)
        sv.page("c")
        sv.cmd({"do": "space", "action": "go", "index": 1})
        time.sleep(1)

        def mine():
            files = list((root / "tabs").glob("*.json")) if (root / "tabs").exists() else []
            return json.load(open(files[0])) if files else None

        def listing_has(*ends):
            got = mine()
            return got if got and all(any(x["url"].endswith(e) for x in got["tabs"]) for e in ends) else None

        mac = wait(lambda: listing_has("/a", "/b", "/c", "/d"))
        t.ok("this Mac's file is written", mac is not None, mac)
        if not mac: return t
        if sample:
            out = sample / "Manifold Sync" / "tabs"
            out.mkdir(parents=True, exist_ok=True)
            shutil.copy(next((root / "tabs").glob("*.json")), out)
        two = next((s["id"] for s in mac["spaces"] if s["name"] == "Two"), None)
        t.ok("its spaces are listed", two is not None and any(s["id"] == FIRST for s in mac["spaces"]), mac["spaces"])
        by_end = lambda end: next((x for x in mac["tabs"] if x["url"].endswith(end)), {})
        t.ok("a tab of the space on screen", by_end("/b").get("space") == FIRST and not by_end("/b").get("pin"), by_end("/b"))
        t.ok("a tab of the space put aside", by_end("/c").get("space") == two, by_end("/c"))
        t.ok("a tab of a space no window has opened", by_end("/d").get("space") == SAVED, by_end("/d"))
        t.ok("the pin, with its id", by_end("/a").get("pin") is not None, by_end("/a"))
        t.ok("no tab is listed twice", len({(x.get("space"), x["url"], x.get("pin")) for x in mac["tabs"]}) == len(mac["tabs"]), mac["tabs"])

        ids = {k: str(uuid.uuid4()).upper() for k in ("b", "c", "d", "a", "gone")}
        now = time.time()
        requests = [
            {"id": ids["b"], "mac": mac["device"], "action": "close", "space": FIRST, "url": by_end("/b")["url"], "at": now},
            {"id": ids["c"], "mac": mac["device"], "action": "close", "space": two, "url": by_end("/c")["url"], "at": now},
            {"id": ids["d"], "mac": mac["device"], "action": "close", "space": SAVED, "url": by_end("/d")["url"], "at": now},
            {"id": ids["a"], "mac": mac["device"], "action": "unpin", "pin": by_end("/a")["pin"], "at": now},
            {"id": ids["gone"], "mac": mac["device"], "action": "close", "space": FIRST, "url": f"{sv.BASE}/nowhere", "at": now},
        ]
        (root / "requests").mkdir(parents=True, exist_ok=True)
        (root / "requests" / "PHONE.json").write_text(json.dumps(
            {"format": 1, "device": "PHONE", "name": "Probe iPhone", "written": now, "requests": requests}))

        def outcomes():
            got = mine() or {}
            found = {r["id"]: r["outcome"] for r in got.get("results", [])}
            return found if all(i in found for i in ids.values()) else None

        done = wait(outcomes) or {}
        t.ok("the tab on screen closed", done.get(ids["b"]) == "closed", done)
        t.ok("the tab of the space put aside closed", done.get(ids["c"]) == "closed", done)
        t.ok("the tab of a space no window opened closed", done.get(ids["d"]) == "closed", done)
        kept = [x["url"] for x in json.load(open(f"{sv.SUPPORT}/session-{SAVED}.json"))["tabs"]]
        t.ok("…its file keeps the other tab only", [u.rsplit("/", 1)[-1] for u in kept] == ["e"], kept)
        t.ok("the pin unpinned", done.get(ids["a"]) == "unpinned", done)
        t.ok("a tab that isn't there: missing", done.get(ids["gone"]) == "missing", done)
        after = wait(lambda: (lambda m: m if m and not any(x["url"].endswith(("/b", "/c")) for x in m["tabs"]) else None)(mine()))
        t.ok("the list no longer has them", after is not None and not any(x.get("pin") for x in after["tabs"] if x["url"].endswith("/a")),
             (after or {}).get("tabs"))
        here = [x.get("url") or "" for x in sv.cmd({"do": "tabs"})["tabs"]]
        t.ok("the window no longer has b", not any(u.endswith("/b") for u in here), here)
        pins = json.load(open(f"{sv.SUPPORT}/pins.json")) if Path(f"{sv.SUPPORT}/pins.json").exists() else {}
        t.ok("pins.json no longer has a", not any(d.get("home", "").endswith("/a") for v in pins.values() for d in v), pins)
    finally:
        sv.finish()
        shutil.rmtree(folder, ignore_errors=True)
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
