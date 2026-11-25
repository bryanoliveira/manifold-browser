#!/usr/bin/env python3
"""Extensions see the open pages of every space of a window
(ExtensionSpaces.swift), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_spaces.py`. It runs
a copy of build/Manifold.app under a bundle id of its own, hidden, in a world
of its own with split_view.py's harness, with the setting
manifold.extensionSpaces on; the copy, its WebKit folders and the world are
removed afterwards.

Why: upstream shows an extension only the row of the space on screen. A space
switch swapped that row for another, so each extension heard every tab of the
space left closed and every tab of the space entered opened. With 10
extensions and a space of 1,700 tabs, one switch sent about 17,000 events and
held the window. Zen shows an extension every workspace's tabs, so a switch
changes only which tab is active. What is checked, with an extension that
counts the tab and group events it hears:

- before any extension is loaded the browser follows no tab at all;
- the extension sees the open pages of both spaces, and a group of the space
  not on screen; a tab never loaded isn't shown to it (WebKit's tabs.query
  costs the square of the tabs it is shown);
- a space switch sends no tab created or removed, and no group event; it
  activates a tab; every tab keeps its id, its index and its window;
- chrome.tabs.update({active: true}) on a tab of the other space goes to that
  space and selects it;
- reloading a tab of the other space works;
- closing a tab of the other space takes it out of that space;
- an extension loaded later sees every space's tabs too;
- one kept to some sites (Runs on: Some sites), without the "tabs"
  permission, sees only the pages on its sites and the tab on screen; a page
  that comes onto its sites opens for it, and one that leaves closes;
- with every extension gone, the browser follows no tab again.

`python3 Tests/extension_spaces.py --measure [N] [--extensions K] [--off]
[--app PATH]` times a space switch instead: N tabs asleep in 10 open groups
in the first space (default 1700), a small second space, K extensions loaded
(default 10) that each listen to tabs.onCreated, onRemoved, onUpdated and
onActivated. It comes back into the big space three times and prints the
main thread's time for each. `--off` leaves the setting off (upstream's way);
`--app` measures another build, for one from before the change.

`python3 Tests/extension_spaces.py --steady [N] [--extensions K] [--off]`
times what extensions cost while you use a small space, a space of N tabs
waiting beside it: K extensions that ask for the active tab and for every
tab at each tab update and activation, as many do. It picks six pages and
loads three, three times, and prints the main thread's time. Shown every tab,
WebKit's tabs.query costs the square of the tabs: 12 to 108 seconds here,
against half a second shown the open pages.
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

sv.use("extension-spaces")
BUNDLE = "io.szero.manifold.extspaces"
KEY = "manifold.extensionSpaces"
work = Path(tempfile.mkdtemp(prefix="search-extspaces-"))

# Counts every tab and group event it hears, kept in storage a moment after
# the last one: a worker may be put away between two looks.
BACKGROUND = """
const counts = { created: 0, removed: 0, updated: 0, activated: 0, moved: 0, attached: 0, detached: 0,
                 groupCreated: 0, groupRemoved: 0 };
let saving = null;
const note = (kind) => {
  counts[kind]++;
  if (!saving) saving = setTimeout(() => { saving = null; chrome.storage.local.set({ counts }); }, 150);
};
chrome.tabs.onCreated.addListener(() => note("created"));
chrome.tabs.onRemoved.addListener(() => note("removed"));
chrome.tabs.onUpdated.addListener(() => note("updated"));
chrome.tabs.onActivated.addListener(() => note("activated"));
chrome.tabs.onMoved.addListener(() => note("moved"));
chrome.tabs.onAttached.addListener(() => note("attached"));
chrome.tabs.onDetached.addListener(() => note("detached"));
if (chrome.tabGroups) {
  chrome.tabGroups.onCreated.addListener(() => note("groupCreated"));
  chrome.tabGroups.onRemoved.addListener(() => note("groupRemoved"));
}
"""


def extension(name, folder, permissions=("tabs", "tabGroups", "storage")):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "manifest.json").write_text(json.dumps({
        "manifest_version": 3, "name": name, "version": "1.0",
        "permissions": list(permissions),
        "host_permissions": ["<all_urls>"],
        "background": {"service_worker": "background.js"},
    }))
    (folder / "background.js").write_text(BACKGROUND)
    (folder / "probe.html").write_text("<!doctype html><title>probe</title><p>probe")
    return folder


def probe_copy(source):
    app = work / "Manifold.app"
    shutil.rmtree(app, ignore_errors=True)
    shutil.copytree(source, app, symlinks=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", f"Set :CFBundleIdentifier {BUNDLE}", str(app / "Contents/Info.plist")], check=True)
    (app / "Contents/embedded.provisionprofile").unlink(missing_ok=True)
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(Path(sv.ROOT, "Search.entitlements")), "--deep", str(app)],
                   check=True, capture_output=True)
    return str(app)


def install(folder, name, within=30):
    sv.cmd({"do": "ext-folder", "path": str(folder), "yes": True})
    until = time.time() + within
    while time.time() < until:
        found = next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["name"] == name and x["loaded"]), None)
        if found: return found["id"]
        time.sleep(0.25)
    return None


def run(tab, js, within=15):
    """A promise's value from an extension's page, by `eval` in its tab."""
    sv.cmd({"do": "eval", "id": tab, "js": "window.__r = undefined; Promise.resolve().then(() => (" + js + "))"
            ".then((v) => { window.__r = JSON.stringify({ ok: v === undefined ? null : v }); },"
            " (e) => { window.__r = JSON.stringify({ error: String((e && e.message) || e) }); }); 1"})
    until = time.time() + within
    while time.time() < until:
        got = sv.cmd({"do": "eval", "id": tab, "js": "window.__r || ''"}).get("value")
        if got: return json.loads(got)
        time.sleep(0.1)
    return {"error": "no answer"}


QUERY = "chrome.tabs.query({}).then((ts) => ts.map((t) => ({ id: t.id, url: t.url || '', title: t.title || '', index: t.index, windowId: t.windowId, active: t.active })))"


def counts(tab, settle=1.5):
    time.sleep(settle)
    return (run(tab, "chrome.storage.local.get('counts').then((r) => r.counts || {})").get("ok") or {})


def space(**f): return sv.cmd({"do": "space", **f})


def status(): return sv.cmd({"do": "space", "action": "extensions"})


def by_url(tabs, end):
    return next((t for t in tabs if t["url"].endswith(end)), None)


def checks():
    t = sv.T()
    sv.APP = probe_copy(Path(sv.ROOT, "build", "Manifold.app"))
    try:
        sv.setup(spaces=True, **{"tabs.groups": True, KEY: True})
        Path(sv.SUPPORT).mkdir(parents=True, exist_ok=True)
        Path(f"{sv.SUPPORT}/session.json").write_text(json.dumps({
            "tabs": [{"url": f"{sv.BASE}/a", "title": "a", "muted": False},
                     {"url": f"{sv.BASE}/b", "title": "b", "muted": False}], "active": 0}))
        sv.launch()
        space(action="new", name="Two")
        c, d = sv.page("c"), sv.page("d")
        sv.cmd({"do": "group", "id": d, "new": True, "name": "Far"})
        space(action="go", index=1)
        time.sleep(1)
        st = status()
        t.ok("no extension loaded: no tab followed", st.get("followed") == 0 and st.get("recorded") == 0, st)

        one = install(extension("Counter", work / "counter"), "Counter")
        t.ok("the extension loads", one is not None)
        if not one: return t
        st = status()
        t.ok("once one is loaded, every space's tabs are followed", st.get("followed", 0) >= 4 and st.get("recorded") == st.get("followed"), st)

        # A page of the extension's in each space, to ask from.
        space(action="go", index=2); time.sleep(1)
        far = sv.cmd({"do": "ext-page", "id": one, "path": "probe.html"})["id"]
        space(action="go", index=1); time.sleep(1)
        near = sv.cmd({"do": "ext-page", "id": one, "path": "probe.html"})["id"]
        time.sleep(1)

        before = run(near, QUERY).get("ok") or []
        urls = [x["url"] for x in before]
        t.ok("it sees the open pages of both spaces", all(by_url(before, "/" + n) for n in "acd"), urls)
        t.ok("…and not a tab never loaded", by_url(before, "/b") is None, urls)
        t.ok("one window, indexes 0 to n-1", len({x["windowId"] for x in before}) == 1
             and sorted(x["index"] for x in before) == list(range(len(before))), before)
        groups = run(near, "chrome.tabGroups.query({}).then((gs) => gs.map((g) => g.title))").get("ok")
        t.ok("a group of the space not on screen is listed", groups == ["Far"], groups)

        c0 = counts(near)
        space(action="go", index=2)
        c1 = counts(far)
        diff = {k: c1.get(k, 0) - c0.get(k, 0) for k in set(c0) | set(c1)}
        t.ok("a space switch opens and closes no tab", diff.get("created") == 0 and diff.get("removed") == 0, diff)
        t.ok("…moves none", diff.get("moved") == 0 and diff.get("attached") == 0 and diff.get("detached") == 0, diff)
        t.ok("…and only activates one", diff.get("activated", 0) >= 1, diff)
        t.ok("…and no group comes or goes", diff.get("groupCreated") == 0 and diff.get("groupRemoved") == 0, diff)
        after = run(far, QUERY).get("ok") or []
        place = lambda tabs: {x["id"]: (x["index"], x["windowId"]) for x in tabs}
        t.ok("every tab keeps its id, index and window", place(after) == place(before), (place(before), place(after)))
        active = [x["url"] for x in after if x["active"]]
        t.ok("the tab in front is the other space's", len(active) == 1 and not active[0].endswith(("/a", "/b")), active)

        t.ok("a tab never loaded is still not shown to it", by_url(after, "/b") is None, [x["url"] for x in after])

        a = by_url(after, "/a")
        # Asked from the other space's page, which is off screen once it works.
        got = sv.cmd({"do": "eval", "id": far, "js": f"chrome.tabs.update({a['id']}, {{ active: true }}); 1"}) if a else {}
        time.sleep(1.5)
        look = space(action="look")
        st = sv.sp("state")
        front = next((x["url"] for x in st["tabs"] if x["id"] == st["activeID"]), "")
        t.ok("activating a tab of the other space goes to that space and selects it",
             look["current"] != "Two" and front.endswith("/a"), (got, look["current"], front))

        cc = by_url(after, "/c")
        got = run(near, f"chrome.tabs.reload({cc['id']})") if cc else {}
        t.ok("a tab of the other space reloads", "error" not in got, got)
        removed0 = counts(near, settle=0).get("removed", 0)
        parked = lambda: sum(n for row in space(action="look")["parked"] for n in row.values())
        held = parked()
        got = run(near, f"chrome.tabs.remove({cc['id']})") if cc else {}
        time.sleep(1)
        now = run(near, QUERY).get("ok") or []
        t.ok("closing a tab of the other space takes it out of that space",
             "error" not in got and not by_url(now, "/c") and parked() == held - 1, (got, held, parked()))
        t.ok("…and is told as removed", counts(near).get("removed", 0) == removed0 + 1)

        two = install(extension("Later", work / "later"), "Later")
        page = sv.cmd({"do": "ext-page", "id": two, "path": "probe.html"})["id"] if two else None
        time.sleep(1)
        answer = run(page, QUERY) if page else {}
        seen = answer.get("ok") or []
        t.ok("an extension loaded later sees every space's tabs", by_url(seen, "/d") is not None and by_url(seen, "/a") is not None,
             (answer, two, page))

        # Kept to one site: localhost, the same server under another name.
        other = sv.BASE.replace("127.0.0.1", "localhost")
        kept = install(extension("Kept", work / "kept", permissions=("storage",)), "Kept")
        t.ok("an extension without the tabs permission loads", kept is not None)
        if kept:
            got = sv.cmd({"do": "ext-sites", "id": kept, "mode": "some", "hosts": ["localhost"]})
            t.ok("…kept to localhost", got.get("mode") == "some" and got.get("hosts") == ["localhost"], got)
            sv.sp("open", url=f"{other}/e"); time.sleep(1)
            mine = sv.cmd({"do": "ext-page", "id": kept, "path": "probe.html"})["id"]
            time.sleep(1)
            seen = run(mine, QUERY).get("ok") or []
            urls = [x["url"] for x in seen]
            t.ok("it sees the page on its site", by_url(seen, "/e") is not None, urls)
            t.ok("…and the tab on screen, its own page", any(x["active"] for x in seen), seen)
            t.ok("…and no page of another site", not any(by_url(seen, "/" + n) for n in "ad"), urls)
            t.ok("its indexes are its own, 0 to n-1", sorted(x["index"] for x in seen) == list(range(len(seen))), seen)
            a = next((x["id"] for x in sv.cmd({"do": "tabs"})["tabs"] if (x.get("url") or "").endswith("/a")), None)
            if a:
                sv.cmd({"do": "go", "id": a, "url": f"{other}/moved"}); time.sleep(1.5)
                seen = run(mine, QUERY).get("ok") or []
                t.ok("a page that comes onto its site opens for it", by_url(seen, "/moved") is not None, [x["url"] for x in seen])
                sv.cmd({"do": "go", "id": a, "url": f"{sv.BASE}/back"}); time.sleep(1.5)
                seen = run(mine, QUERY).get("ok") or []
                t.ok("…and closes when it leaves", by_url(seen, "/back") is None and by_url(seen, "/moved") is None,
                     [x["url"] for x in seen])

        for gone in (one, two, kept):
            if gone: sv.cmd({"do": "ext-remove", "id": gone})
        time.sleep(1)
        space(action="go", index=2); time.sleep(0.5); space(action="go", index=1); time.sleep(0.5)
        st = status()
        t.ok("every extension gone: no tab followed again", st.get("followed") == 0 and st.get("recorded") == 0, st)
    finally:
        sv.finish()
    return t


def world(n, groups):
    """N tabs asleep in the first space, spread over `groups` open groups,
    as a Zen space's folders came in (many_tabs.py's world)."""
    Path(sv.SUPPORT).mkdir(parents=True, exist_ok=True)
    ids = [str(uuid.uuid4()).upper() for _ in range(groups)]
    tabs = [{"url": f"https://example.com/{i}", "title": f"Page {i}", "muted": False, "groupID": ids[i * groups // n]}
            for i in range(n)]
    shape = {"tabs": tabs, "active": 0, "groups": [{"id": g, "name": f"Folder {k}", "collapsed": False} for k, g in enumerate(ids)]}
    Path(f"{sv.SUPPORT}/session.json").write_text(json.dumps(shape))


def measure(n, k, on, source):
    sv.APP = probe_copy(source)
    rows = []
    try:
        sv.setup(spaces=True, sidebar=True, **{"tabs.groups": True, "manifold.columnMemo": True,
                                               KEY: on})
        world(n, 10)
        sv.launch()
        space(action="new", name="Small")
        loaded = 0
        began = time.time()
        for i in range(k):
            if install(extension(f"Counter {i + 1}", work / f"counter{i + 1}"), f"Counter {i + 1}", within=60): loaded += 1
        print(f"  {loaded} of {k} extensions loaded in {time.time() - began:.1f} s")
        time.sleep(3)
        for _ in range(3):
            space(action="go", index=2)
            time.sleep(2)
            began = time.time()
            call = sv.cmd({"do": "space", "action": "measure", "op": "switch", "index": 1})["callMs"]
            # The bench answers on the main thread: the first answer after
            # the switch comes once what the switch set going is done.
            sv.cmd({"do": "extensions"})
            busy = (time.time() - began) * 1000
            time.sleep(1.5)
            got = sv.cmd({"do": "space", "action": "measured"})
            p = got["passes"]
            rows.append((round(p.get("total", 0)), round(p.get("max", 0)), int(p.get("over16", 0)), got["tabs"], round(call), round(busy)))
    finally:
        sv.finish()
    return rows


ASKING = """
const ask = () => { chrome.tabs.query({active: true, currentWindow: true}); chrome.tabs.query({}); };
chrome.tabs.onUpdated.addListener(ask);
chrome.tabs.onActivated.addListener(ask);
"""


def steady(n, k, on, source):
    global BACKGROUND
    BACKGROUND = ASKING
    sv.APP = probe_copy(source)
    rows = []
    try:
        sv.setup(spaces=True, sidebar=True, **{"tabs.groups": True, "manifold.columnMemo": True,
                                               KEY: on})
        world(n, 10)
        sv.launch()
        space(action="new", name="Small")
        space(action="go", index=2); time.sleep(1)
        pages = [sv.page(f"p{i}") for i in range(6)]
        for i in range(k):
            install(extension(f"Asker {i + 1}", work / f"asker{i + 1}"), f"Asker {i + 1}", within=60)
        time.sleep(4)
        for run in range(3):
            sv.cmd({"do": "space", "action": "measure", "op": "idle"})
            for p in pages:
                sv.cmd({"do": "select", "id": p}); time.sleep(0.15)
            for p in pages[:3]:
                sv.cmd({"do": "go", "id": p, "url": f"{sv.BASE}/r{run}-{p}"}); time.sleep(0.3)
            sv.cmd({"do": "extensions"})
            time.sleep(1.5)
            p = sv.cmd({"do": "space", "action": "measured"})["passes"]
            rows.append((round(p.get("total", 0)), round(p.get("max", 0)), int(p.get("over16", 0))))
    finally:
        sv.finish()
    return rows


def main():
    args = sys.argv[1:]
    if "--steady" in args:
        number = lambda flag, default: int(args[args.index(flag) + 1]) if flag in args else default
        n = next((int(a) for a in args if a.isdigit() and args[args.index(a) - 1] not in ("--extensions",)), 1700)
        on = "--off" not in args
        print(f"a small space beside {n} tabs, {number('--extensions', 10)} extensions asking, {KEY} {'on' if on else 'off'}")
        for total, worst, over in steady(n, number("--extensions", 10), on, Path(sv.ROOT, "build", "Manifold.app")):
            print(f"  six picks and three loads: main thread {total} ms, worst pass {worst} ms, {over} passes over 16 ms")
        return 0
    if "--measure" not in args:
        t = checks()
        t.done()
        return 1 if t.failed else 0
    number = lambda flag, default: int(args[args.index(flag) + 1]) if flag in args else default
    n = next((int(a) for a in args if a.isdigit() and args[args.index(a) - 1] not in ("--extensions",)), 1700)
    k = number("--extensions", 10)
    source = Path(args[args.index("--app") + 1]) if "--app" in args else Path(sv.ROOT, "build", "Manifold.app")
    on = "--off" not in args
    print(f"{n} tabs in 10 open groups, {k} extensions, {KEY} {'on' if on else 'off'}, {source}")
    for total, worst, over, tabs, call, busy in measure(n, k, on, source):
        print(f"  back into the big space ({tabs} tabs): the switch itself {call} ms, answering again after {busy} ms;"
              f" main thread {total} ms in all, worst pass {worst} ms, {over} passes over 16 ms")
    return 0


if __name__ == "__main__":
    try:
        code = main()
    finally:
        for kind in ("WebKit", "Caches", "HTTPStorages"):
            shutil.rmtree(Path.home() / "Library" / kind / BUNDLE, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)
    sys.exit(code)
