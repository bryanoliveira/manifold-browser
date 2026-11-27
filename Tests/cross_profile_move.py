#!/usr/bin/env python3
"""Move to Space into another profile's space (Sources/Search/CrossProfileMove.swift).

Build first (`./build.sh`), then `python3 Tests/cross_profile_move.py`. A
hidden probe in a world of its own makes a second profile, Work, with a
window of its own. Checked:
- Move to Space offers Work's spaces;
- a tab moved to Work's space on screen in Work's window: gone from the
  first window, there in Work's, its page in Work's store of cookies and
  sign-ins, seeing Work's cookie and not Personal's;
- a tab moved to a Work space that window holds aside: there when the window
  goes to that space, in Work's store;
- a tab moved to a Work space no window holds (Work's window closed): at the
  end of the space's file.
"""
import json
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("cross-profile-move")


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"<!doctype html><title>page</title><p>page"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


site = ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=site.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{site.server_port}"


def wait(check, within=8):
    for _ in range(int(within / 0.2)):
        got = check()
        if got: return got
        time.sleep(0.2)
    return check()


def tabs(window):
    return sv.cmd({"do": "tabs", "window": window}).get("tabs", [])


def opened(window, path):
    # The bench's tab takes the store of the space in front: its window first.
    sv.cmd({"do": "windows", "action": "front", "n": window})
    got = sv.cmd({"do": "open", "url": f"{SITE}{path}", "window": window})
    return got.get("id")


def js(window, tab, code):
    return sv.cmd({"do": "eval", "id": tab, "window": window, "js": code}).get("value")


def stores(window):
    return sv.cmd({"do": "space", "action": "move-profile", "stores": True, "window": window}).get("stores", {})


def move(tab, to):
    return sv.cmd({"do": "space", "action": "move-profile", "id": tab, "to": to, "window": 1})


def main():
    t = sv.T()
    try:
        sv.setup(spaces=True)
        sv.launch()
        work = sv.cmd({"do": "profile", "action": "new", "name": "Work"})
        sv.cmd({"do": "profile", "action": "window", "name": "Work"})
        wait(lambda: len(sv.cmd({"do": "windows"}).get("windows", [])) >= 2)
        mine = opened(1, "/who?mine")
        theirs = opened(2, "/who?theirs")
        time.sleep(1.5)
        personal, workstore = stores(1).get(mine[:8]), stores(2).get(theirs[:8])
        t.ok("each profile's pages in a store of its own", personal and workstore and personal != workstore, (personal, workstore))
        # Each profile's own cookie on the site.
        js(1, mine, "document.cookie='p=1; path=/'; 1")
        js(2, theirs, "document.cookie='w=1; path=/'; 1")

        offered = sv.cmd({"do": "space", "action": "move-profile", "window": 1}).get("targets", [])
        names = {x["profile"]: [s["id"] for s in x["spaces"]] for x in offered}
        t.ok("Move to Space offers Work's spaces", "Work" in names and work.get("home") in names.get("Work", []), offered)

        # On screen in Work's window.
        a = opened(1, "/who?a")
        time.sleep(1)
        t.ok("in Personal, the page is in Personal's store", stores(1).get(a[:8]) == personal, stores(1))
        before = len(tabs(2))
        move(a, work["home"])
        t.ok("moved: gone from the first window", wait(lambda: not any(x["id"].startswith(a[:8]) for x in tabs(1))), tabs(1))
        landed = wait(lambda: next((x for x in tabs(2) if x.get("url", "").endswith("/who?a")), None))
        t.ok("…there in Work's window, behind", landed is not None and len(tabs(2)) == before + 1, tabs(2))
        t.ok("…in Work's store, not Personal's", landed is not None and stores(2).get(landed["id"][:8]) == workstore,
             (landed, stores(2), workstore))
        if landed:
            sv.cmd({"do": "windows", "action": "front", "n": 2})
            sv.cmd({"do": "select", "id": landed["id"], "window": 2})
            seen = wait(lambda: js(2, landed["id"], "document.readyState == 'complete' ? 'got:' + document.cookie : ''"))
            t.ok("…seeing Work's cookie, not Personal's", seen and "w=1" in seen and "p=1" not in seen, seen)

        # Held aside in Work's window.
        sv.cmd({"do": "space", "action": "new", "name": "Work Two", "window": 2})
        time.sleep(1)
        two = next((s["id"] for x in sv.cmd({"do": "space", "action": "move-profile", "window": 1})["targets"]
                    if x["profile"] == "Work" for s in x["spaces"] if s["name"] == "Work Two"), None)
        sv.cmd({"do": "space", "action": "go", "index": 1, "window": 2})
        time.sleep(1)
        b = opened(1, "/who?b")
        time.sleep(1)
        move(b, two)
        t.ok("moved to a space held aside: gone from the first window",
             wait(lambda: not any(x["id"].startswith(b[:8]) for x in tabs(1))), tabs(1))
        sv.cmd({"do": "space", "action": "go", "index": 2, "window": 2})
        held = wait(lambda: next((x for x in tabs(2) if x.get("url", "").endswith("/who?b")), None))
        t.ok("…there when Work's window goes to that space", held is not None, tabs(2))
        t.ok("…in a store of Work's, not Personal's", held is not None and stores(2).get(held["id"][:8]) not in (None, personal),
             (held, stores(2)))

        # No window holds it.
        sv.cmd({"do": "windows", "action": "close", "n": 2})
        wait(lambda: len(sv.cmd({"do": "windows"}).get("windows", [])) == 1)
        c = opened(1, "/who?c")
        time.sleep(1)
        move(c, two)
        t.ok("moved to a space no window holds: gone from the first window",
             wait(lambda: not any(x["id"].startswith(c[:8]) for x in tabs(1))), tabs(1))
        saved = json.load(open(f"{sv.SUPPORT}/session-{two}.json"))
        t.ok("…at the end of the space's file", saved["tabs"] and saved["tabs"][-1]["url"].endswith("/who?c"),
             [x["url"] for x in saved["tabs"]])
    finally:
        sv.finish()
        site.shutdown()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
