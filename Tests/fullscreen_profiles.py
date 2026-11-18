#!/usr/bin/env python3
"""A space of another profile chosen in full screen: the windows trade
browsers and stay where they are (Sources/Search/FullScreenProfiles.swift).

Build first (`./build.sh`), then `python3 Tests/fullscreen_profiles.py`. A
hidden probe never goes into full screen, so the switch is told to take the
window on screen as being in it (`space fullscreen on`). Nothing is ever
ordered onto a screen. With Settings › Profiles in one window on, checked:
- SwiftUI's window, on screen: ⌃2 (Raycast's space) puts Raycast's browser
  in it and Personal's in Raycast's window, tucked; the page on show is
  drawn in its browser's new window; nothing reloads; the Window menu lists
  the one on screen only;
- back to Personal: each in its first window again, nothing reloaded;
- two windows made here (neither SwiftUI's): the same, by trading their
  views;
- the merged window closed and brought back with ⇧⌘T: both browsers, with
  their tabs;
- out of full screen, upstream's swap as before (Raycast's own window comes
  on screen), and `Tests/profiles_one_window.py` passes unchanged.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("fullscreen-profiles")
hits = {}


class Site(BaseHTTPRequestHandler):
    def do_GET(self):
        hits[self.path] = hits.get(self.path, 0) + 1
        body = f"<!doctype html><title>{self.path.strip('/')}</title><p>{self.path}".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=srv.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{srv.server_port}"


def c(req, window=None):
    if window: req = {**req, "window": window}
    return sv.cmd(req)


def fs(on=None):
    req = {"do": "space", "action": "fullscreen"}
    if on is not None: req["on"] = on
    return sv.cmd(req)["windows"]


def shown():
    return [w for w in c({"do": "windows"})["windows"] if w["shown"]]


def of(ws, profile, scene=None):
    return next((w for w in ws if w["profile"] == profile and (scene is None or w["scene"] == scene)), None)


def open_tab(url, window=None):
    r = c({"do": "split", "action": "open", "url": url}, window)["resultID"]
    time.sleep(1)
    return r


def main():
    t = sv.T()
    try:
        sv.setup(spaces=True, **{"profiles.oneWindow": True})
        sv.launch()
        c({"do": "profile", "action": "new", "name": "Raycast"})
        time.sleep(0.8)
        open_tab(f"{SITE}/personal")
        # Raycast's window made out of full screen, as upstream makes it.
        c({"do": "space", "action": "go", "index": 2})
        time.sleep(1.5)
        open_tab(f"{SITE}/raycast", window=2)
        c({"do": "space", "action": "go", "index": 1}, window=2)
        time.sleep(1.5)
        ws = fs(True)
        p, r = of(ws, "Personal"), of(ws, "Raycast")
        t.ok("start: Personal's on screen in SwiftUI's window, Raycast's tucked",
             p and r and p["scene"] and not p["tucked"] and r["tucked"], ws)
        screen, away = p["window"], r["window"]

        print("— SwiftUI's window in full screen: ⌃2")
        c({"do": "space", "action": "go", "index": 2})
        time.sleep(1.5)
        ws = fs()
        p, r = of(ws, "Personal"), of(ws, "Raycast")
        t.ok("Raycast's browser in the full-screen window", r["window"] == screen, (screen, r["window"]))
        t.ok("Personal's in the window Raycast's was in", p["window"] == away, (away, p["window"]))
        t.ok("Raycast's in front, Personal's tucked", not r["tucked"] and r["front"] and p["tucked"], ws)
        t.ok("Raycast's is SwiftUI's now, Personal's not", r["scene"] and not p["scene"], ws)
        t.ok("Raycast's page is drawn in the full-screen window", r["page"] == screen, (screen, r["page"]))
        t.ok("only the window on screen is in the Window menu", r["inWindowMenu"] and not p["inWindowMenu"], ws)
        t.ok("no page loaded again", hits.get("/personal") == 1 and hits.get("/raycast") == 1, hits)
        t.ok("no window reached the screen", not shown(), shown())

        print("— and back")
        c({"do": "space", "action": "go", "index": 1}, window=r["n"])
        time.sleep(1.5)
        ws = fs()
        p, r = of(ws, "Personal"), of(ws, "Raycast")
        t.ok("Personal's in the full-screen window again", p["window"] == screen and not p["tucked"], ws)
        t.ok("Raycast's back in its own", r["window"] == away and r["tucked"], ws)
        t.ok("Personal's page drawn there again", p["page"] == screen, (screen, p["page"]))
        t.ok("still no page loaded again", hits.get("/personal") == 1 and hits.get("/raycast") == 1, hits)

        print("— two windows made here")
        fs(False)
        c({"do": "windows", "action": "new"})
        time.sleep(1.2)
        ws = fs()
        third = ws[-1]
        other = 1 if third["profile"] == "Raycast" else 2
        back = 3 - other
        open_tab(f"{SITE}/second", window=third["n"])
        # Out of full screen: the other profile's window made, as upstream.
        c({"do": "space", "action": "go", "index": other}, window=third["n"])
        time.sleep(1.5)
        ws = fs()
        made = [w for w in ws if w["n"] > third["n"]]
        t.ok("out of full screen, a window of its own made for the other profile (as upstream)",
             len(made) == 1 and made[0]["profile"] != third["profile"] and not made[0]["tucked"], ws)
        w3, w4 = third["window"], made[0]["window"]
        open_tab(f"{SITE}/made", window=made[0]["n"])
        c({"do": "space", "action": "go", "index": back}, window=made[0]["n"])
        time.sleep(1.5)
        ws = fs(True)
        first = next(w for w in ws if w["n"] == third["n"])
        t.ok("back in the first: its own window on screen", first["window"] == w3 and not first["tucked"], ws)
        c({"do": "space", "action": "go", "index": other}, window=third["n"])
        time.sleep(1.5)
        ws = fs()
        mine, theirs = next(w for w in ws if w["n"] == third["n"]), next(w for w in ws if w["n"] == made[0]["n"])
        t.ok("full screen: the other profile's browser in that window", theirs["window"] == w3 and not theirs["tucked"], ws)
        t.ok("the first browser in the other window, tucked", mine["window"] == w4 and mine["tucked"], ws)
        t.ok("the page on show drawn in the full-screen window", theirs["page"] == w3, (w3, theirs["page"]))
        t.ok("neither is SwiftUI's", not mine["scene"] and not theirs["scene"], ws)
        t.ok("the first merged window untouched", [w["window"] for w in ws if w["scene"]] == [screen], ws)
        t.ok("still no page loaded again", hits.get("/second") == 1 and hits.get("/made") == 1, hits)
        c({"do": "space", "action": "go", "index": back}, window=theirs["n"])
        time.sleep(1.5)
        ws = fs()
        mine, theirs = next(w for w in ws if w["n"] == third["n"]), next(w for w in ws if w["n"] == made[0]["n"])
        t.ok("and back: each in its first window", mine["window"] == w3 and theirs["window"] == w4 and not mine["tucked"], ws)
        t.ok("its page drawn there", mine["page"] == w3, (w3, mine["page"]))
        c({"do": "space", "action": "go", "index": other}, window=third["n"])
        time.sleep(1.5)
        theirs = next(w for w in fs() if w["n"] == made[0]["n"])

        print("— closed, then ⇧⌘T")
        c({"do": "windows", "action": "close", "n": theirs["n"]})
        time.sleep(1.5)
        ws = fs()
        t.ok("the merged window closed whole", len(ws) == 2, [(w["profile"], w["window"]) for w in ws])
        c({"do": "windows", "action": "reopen"})
        time.sleep(1.5)
        ws = fs()
        again = [w for w in ws if any("/second" in u for u in w["tabs"])]
        t.ok("⇧⌘T brings it back with its tabs", len(ws) == 4 and len(again) == 1, [(w["profile"], w["tabs"]) for w in ws])
        t.ok("no window reached the screen", not shown(), shown())

        print("— out of full screen")
        fs(False)
        first = next(w for w in fs() if w["scene"])
        c({"do": "windows", "action": "front", "n": first["n"]})
        time.sleep(0.8)
        c({"do": "space", "action": "go", "index": 2}, window=first["n"])
        time.sleep(1.5)
        ws = fs()
        p, r = of(ws, "Personal", True), next((w for w in ws if w["profile"] == "Raycast" and w["window"] == away), None)
        t.ok("Raycast's own window comes in front, as upstream", r and not r["tucked"] and p and p["tucked"] and p["window"] == screen, ws)
    except Exception as error:
        t.ok("ran to the end", False, repr(error))
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
