#!/usr/bin/env python3
"""Where each extension runs (ExtensionSites.swift), checked in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/extension_sites.py`.

Three test extensions leave a mark on every page their content script runs
in. The pages come from one local server under two host names, localhost and
127.0.0.1, so one extension can be allowed on one and refused on the other.
For each choice (all sites, specific sites, when you click it) and for the
never-list, the script opens a fresh page on each host and reads the marks.
It also asks each extension's own page which tabs chrome.scripting can reach,
and asks WebKit for its permission status, so host access is checked as well
as injection. The choices are set through the bench (ForkBench "sites"), the
same code the Settings panel and the toolbar menu call.
"""
import json
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("extension-sites")

PORT = sv.srv.server_port
L = f"http://localhost:{PORT}"
N = f"http://127.0.0.1:{PORT}"


def manifest(name, hosts, permissions):
    return {
        "manifest_version": 3, "name": name, "version": "1.0", "description": "Leaves a mark.",
        "permissions": permissions, "host_permissions": hosts, "action": {},
        "content_scripts": [{"matches": hosts, "js": ["mark.js"], "run_at": "document_start"}],
    }


# Asks for every http site, and for activeTab.
HOSTS = manifest("Hosts", ["http://*/*"], ["activeTab", "scripting", "tabs"])
# Asks for <all_urls>, which Extensions.fence holds as *://*/*, and not for
# activeTab: the click choice has to give it that.
EVERY = manifest("Every", ["<all_urls>"], ["scripting", "tabs"])
# Asks for localhost only.
NARROW = manifest("Narrow", ["http://localhost/*"], ["scripting", "tabs"])
MARK = {"Hosts": "data-hosts", "Every": "data-every", "Narrow": "data-narrow"}

LOOK = """const out = [];
  for (const t of await chrome.tabs.query({})) {
    try { const r = await chrome.scripting.executeScript({ target: { tabId: t.id }, func: () => location.hostname + location.pathname }); out.push(r[0].result); } catch (e) {}
  }
  return out;"""


def poll(read, ready, seconds=10):
    end = time.monotonic() + seconds
    while True:
        got = read()
        if ready(got) or time.monotonic() >= end: return got
        time.sleep(0.2)


def install(folder, name):
    sv.cmd({"do": "ext-folder", "path": folder, "yes": True})
    es = poll(lambda: sv.cmd({"do": "extensions"})["extensions"], lambda es: any(e["name"] == name and e["loaded"] for e in es), 20)
    return next(e for e in es if e["name"] == name)


def sites(ext, **fields):
    return sv.cmd({"do": "space", "action": "sites", "id": ext, **fields})


def menu(ext, **fields):
    return sv.cmd({"do": "space", "action": "site-menu", "id": ext, **fields})


def open_page(base, name):
    tab = sv.cmd({"do": "open", "url": f"{base}/{name}"})["id"]
    sv.cmd({"do": "wait", "id": tab, "seconds": 10})
    return tab


def marks(tab):
    got = sv.ev(tab, "[" + ", ".join(f"document.documentElement.getAttribute('{m}')" for m in MARK.values()) + "]")
    return {name for name, value in zip(MARK, got or []) if value == "yes"}


def where(name, step):
    """Which of the two hosts the extension ran on, from a fresh page on each."""
    out = set()
    for host, base in (("localhost", L), ("127.0.0.1", N)):
        tab = open_page(base, step)
        if name in marks(tab): out.add(host)
        sv.cmd({"do": "close", "id": tab})
    return out


def result(page, body):
    sv.ev(page, "window.__result = null; (async () => {" + body + "})().then("
          "value => window.__result = {ok: true, value: value ?? null}, "
          "error => window.__result = {ok: false, error: String(error)}); 0")
    return poll(lambda: sv.ev(page, "window.__result"), lambda x: x is not None)


def reaches(ext, step):
    """Which of the two hosts chrome.scripting can run in, from the extension's own page."""
    tabs = [open_page(L, step), open_page(N, step)]
    page = sv.cmd({"do": "ext-page", "id": ext, "path": "page.html"})["id"]
    sv.cmd({"do": "wait", "id": page, "seconds": 10})
    got = result(page, LOOK)
    for tab in tabs + [page]: sv.cmd({"do": "close", "id": tab})
    found = got.get("value") or []
    return {host for host in ("localhost", "127.0.0.1") if f"{host}/{step}" in found}


def main():
    t = sv.T()
    started = time.monotonic()
    with tempfile.TemporaryDirectory() as root:
        for name, m in (("Hosts", HOSTS), ("Every", EVERY), ("Narrow", NARROW)):
            folder = Path(root, name); folder.mkdir()
            Path(folder, "manifest.json").write_text(json.dumps(m))
            Path(folder, "mark.js").write_text(f"document.documentElement.setAttribute('{MARK[name]}', 'yes')")
            Path(folder, "page.html").write_text("<!doctype html><title>page</title>")
        try:
            sv.setup()
            sv.launch()
            ids = {name: install(str(Path(root, name)), name)["id"] for name in ("Hosts", "Every", "Narrow")}
            hosts, every, narrow = ids["Hosts"], ids["Every"], ids["Narrow"]
            both = {"localhost", "127.0.0.1"}

            # 1. On all sites, the default: what the manifest asks for.
            got = sites(hosts)
            t.ok("a new extension runs on all sites, with nothing stored", got["access"] == "all" and not got["stored"], got)
            t.ok("all sites: Hosts runs on both hosts", where("Hosts", "all") == both)
            t.ok("all sites: Every (<all_urls>) runs on both hosts", where("Every", "all-every") == both)
            t.ok("all sites: Narrow runs only on localhost, all it asked for", where("Narrow", "all-narrow") == {"localhost"})
            t.ok("all sites: Hosts reaches both with chrome.scripting", reaches(hosts, "all-reach") == both)
            got = sites(every)
            t.ok("<all_urls> is held as *://*/*", "*://*/*" in got["granted"], got["granted"])
            print("  info  Every's grants on all sites:", got["granted"], "denials:", got["denied"])

            # 2. The never-list, beside a grant for all hosts.
            got = sites(hosts, never=["127.0.0.1"], urls=[f"{N}/x", f"{L}/x"])
            t.ok("never 127.0.0.1: WebKit denies it and still grants localhost",
                 got["status"] == {f"{N}/x": "denied", f"{L}/x": "granted-implicitly"}, got)
            t.ok("never 127.0.0.1: the denial names the host", "*://127.0.0.1/*" in got["denied"], got["denied"])
            t.ok("never 127.0.0.1: the grant for every http site stays", "http://*/*" in got["granted"], got["granted"])
            t.ok("never 127.0.0.1: Hosts runs only on localhost", where("Hosts", "never") == {"localhost"})
            t.ok("never 127.0.0.1: chrome.scripting can't reach it either", reaches(hosts, "never-reach") == {"localhost"})
            got = sites(every, never=["localhost"], urls=[f"{N}/x", f"{L}/x"])
            t.ok("never localhost beside <all_urls>: *://*/* stays granted", "*://*/*" in got["granted"], got)
            t.ok("never localhost beside <all_urls>: WebKit denies localhost only",
                 got["status"] == {f"{N}/x": "granted-implicitly", f"{L}/x": "denied"}, got["status"])
            t.ok("never localhost: Every runs only on 127.0.0.1", where("Every", "never-every") == {"127.0.0.1"})
            t.ok("never localhost: Every can't script it", reaches(every, "never-every-reach") == {"127.0.0.1"})
            got = sites(every, never=[], urls=[f"{L}/x"])
            t.ok("taken off the never-list, the denial goes", "*://localhost/*" not in got["denied"] and got["status"][f"{L}/x"] == "granted-implicitly", got)
            t.ok("taken off the never-list: Every runs on both again", where("Every", "unnever") == both)

            # 3. On specific sites.
            got = sites(hosts, access="some", sites=["localhost"], never=[], urls=[f"{N}/x", f"{L}/x"])
            t.ok("specific sites: only the listed site is granted, narrowed from http://*/*", got["granted"] == ["http://*.localhost/*"], got["granted"])
            t.ok("specific sites: WebKit grants localhost, not 127.0.0.1",
                 got["status"][f"{L}/x"] == "granted" and not got["status"][f"{N}/x"].startswith("granted"), got["status"])
            t.ok("specific sites: Hosts runs only on localhost", where("Hosts", "some") == {"localhost"})
            t.ok("specific sites: chrome.scripting reaches localhost only", reaches(hosts, "some-reach") == {"localhost"})
            got = sites(every, access="some", sites=["127.0.0.1"])
            t.ok("specific sites with <all_urls>: narrowed to the address", got["granted"] == ["*://127.0.0.1/*"], got["granted"])
            t.ok("specific sites with <all_urls>: Every runs only on 127.0.0.1", where("Every", "some-every") == {"127.0.0.1"})
            got = sites(narrow, access="some", sites=["127.0.0.1"])
            t.ok("a listed site it didn't ask for is reported", got["outside"] == ["127.0.0.1"] and got["granted"] == [], got)
            t.ok("…and it runs nowhere", where("Narrow", "outside") == set())
            got = sites(hosts, never=["localhost"], urls=[f"{L}/x"])
            t.ok("listed and never-listed: never wins", got["status"][f"{L}/x"] == "denied", got)
            t.ok("listed and never-listed: Hosts runs nowhere", where("Hosts", "some-never") == set())
            got = sites(hosts, access="some", sites=[], never=[])
            t.ok("specific sites with none listed: nothing granted", got["granted"] == [] and got["summary"] == ["on no sites"], got)
            t.ok("…and it runs nowhere", where("Hosts", "some-none") == set())

            # 4. When you click it: WebKit's activeTab grant, for that tab.
            for ext in (hosts, every):
                got = sites(ext, access="click", sites=[], never=[])
                t.ok(f"click: {got['summary']}, nothing granted, activeTab held", got["granted"] == [] and got["activeTab"], got)
            t.ok("click: Hosts runs nowhere before a click", where("Hosts", "click") == set())
            a, b = open_page(L, "click-a"), open_page(N, "click-b")
            t.ok("click: nothing on the open pages yet", marks(a) == set() and marks(b) == set())
            sv.cmd({"do": "select", "id": a})
            sv.cmd({"do": "ext-press", "id": hosts})
            got = poll(lambda: marks(a), lambda m: "Hosts" in m, 5)
            t.ok("click on Hosts (asks for activeTab): its script runs in that page", "Hosts" in got, got)
            t.ok("…and not in the other page", "Hosts" not in marks(b))
            sv.cmd({"do": "select", "id": b})
            sv.cmd({"do": "ext-press", "id": every})
            got = poll(lambda: marks(b), lambda m: "Every" in m, 5)
            t.ok("click on Every (didn't ask for activeTab): Manifold's grant lets it run", "Every" in got, got)
            t.ok("…only in the page clicked", "Every" not in marks(a))
            sv.cmd({"do": "go", "id": a, "url": f"{L}/click-same"}); sv.cmd({"do": "wait", "id": a, "seconds": 10})
            t.ok("click: the grant lasts while the tab stays on the site", "Hosts" in marks(a))
            sv.cmd({"do": "go", "id": a, "url": f"{N}/click-moved"}); sv.cmd({"do": "wait", "id": a, "seconds": 10})
            sv.cmd({"do": "go", "id": a, "url": f"{L}/click-back"}); sv.cmd({"do": "wait", "id": a, "seconds": 10})
            t.ok("click: once the tab went to another site, coming back needs a new click", "Hosts" not in marks(a))
            for tab in (a, b): sv.cmd({"do": "close", "id": tab})
            sites(hosts, never=["localhost"])
            a = open_page(L, "click-never")
            sv.cmd({"do": "select", "id": a})
            sv.cmd({"do": "ext-press", "id": hosts})
            time.sleep(1)
            t.ok("click on a never-listed site: nothing runs", "Hosts" not in marks(a))
            sv.cmd({"do": "close", "id": a})
            sites(every, sites=["localhost"])
            t.ok("click with a listed site: runs there without a click", where("Every", "click-listed") == {"localhost"})
            got = sites(every, access="all", sites=[], never=[])
            t.ok("back to all sites: activeTab, which it never asked for, is taken back", not got["activeTab"], got)
            t.ok("back to all sites: Every runs on both again", where("Every", "back") == both)

            # 5. The toolbar menu, on the page in front.
            sites(hosts, access="all", sites=[], never=[])
            a = open_page(L, "menu")
            sv.cmd({"do": "select", "id": a})
            t.ok("menu: the page in front has Hosts's mark", "Hosts" in marks(a))
            got = menu(hosts, never=True, on=True)
            t.ok("menu: Don't Allow on localhost puts it on the never-list", got["never"] == ["localhost"] and not got["allowed"], got)
            sv.cmd({"do": "wait", "id": a, "seconds": 10}); time.sleep(0.5)
            t.ok("menu: the page reloads without the script", "Hosts" not in marks(a))
            got = menu(hosts, allow=True, on=True)
            sv.cmd({"do": "wait", "id": a, "seconds": 10}); time.sleep(0.5)
            t.ok("menu: Allow on localhost takes it off the never-list, and it runs again", got["never"] == [] and "Hosts" in marks(a), got)
            sites(hosts, access="some", sites=[])
            got = menu(hosts, allow=True, on=True)
            t.ok("menu with specific sites: Allow adds the site to the list", got["sites"] == ["localhost"] and got["allowed"], got)
            sv.cmd({"do": "close", "id": a})

            # 6. Open pages keep what was injected until they reload.
            sites(hosts, access="all", sites=[], never=[])
            a = open_page(L, "stale")
            got = sites(hosts, never=["localhost"])
            t.ok("an open page a change applies to is listed for a reload", got["stale"] != [], got)
            t.ok("…and keeps the mark until then", "Hosts" in marks(a))
            sv.cmd({"do": "go", "id": a, "url": f"{L}/stale-again"}); sv.cmd({"do": "wait", "id": a, "seconds": 10})
            t.ok("…and loses it on the next load", "Hosts" not in marks(a))
            sv.cmd({"do": "close", "id": a})

            # 7. Kept across a reload of the extension and a relaunch.
            sites(hosts, access="some", sites=["localhost"], never=["foo.localhost"])
            sv.cmd({"do": "ext-reload", "id": hosts}); time.sleep(2)
            poll(lambda: sv.cmd({"do": "extensions"})["extensions"], lambda es: all(e["loaded"] for e in es), 20)
            got = sites(hosts)
            t.ok("reloaded: the choice is kept", got["access"] == "some" and got["sites"] == ["localhost"] and got["never"] == ["foo.localhost"], got)
            t.ok("reloaded: and applied", where("Hosts", "reloaded") == {"localhost"})
            sv.quit(); time.sleep(1); sv.launch()
            poll(lambda: sv.cmd({"do": "extensions"})["extensions"], lambda es: len(es) == 3 and all(e["loaded"] for e in es), 30)
            got = sites(hosts)
            t.ok("relaunched: the choice is kept", got["access"] == "some" and got["sites"] == ["localhost"], got)
            t.ok("relaunched: and applied at load", where("Hosts", "relaunched") == {"localhost"})
            t.ok("relaunched: the others are unchanged", where("Every", "relaunched-every") == both)

            # 8. Removed, its choice goes with it.
            sv.cmd({"do": "ext-remove", "id": narrow})
            sv.cmd({"do": "ext-remove", "id": hosts}); time.sleep(0.5)
            stored = subprocess.run(["defaults", "read", sv.SUITE, f"manifold.extensionSites.{hosts}"], capture_output=True).returncode == 0
            t.ok("removed: its choice is forgotten", not stored)
        finally:
            sv.finish()
    t.done()
    print(f"took {time.monotonic() - started:.0f} s")
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
