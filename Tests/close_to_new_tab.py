#!/usr/bin/env python3
"""Closing a tab with nothing to go back to opens a new tab
(Sources/Search/CloseToNewTab.swift).

Build first (`./build.sh`), then `python3 Tests/close_to_new_tab.py`. A hidden
probe in a world of its own, with the setting on, is driven with trusted
clicks (`tap`) and ⌘W (`press`). Checked:
- a page a link just opened, closed: back to the page the link was in, as
  upstream does;
- the same page closed after visiting another tab: back to the page its link
  was in (upstream landed beside it);
- a tab no link opened: a new empty tab in front, the other tabs still there;
- that empty tab closed: the tab beside it, not another empty tab;
- the setting off: the tab beside it, as upstream.
"""
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("close-to-new-tab")

STYLE = 'style="display:block;font-size:30px;line-height:60px;padding:0 20px"'


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        page = urlparse(self.path).path
        if page.startswith("/links"):
            body = f'<title>links</title><a id="b1" target="_blank" href="/front-1" {STYLE}>front 1</a>'
        else:
            body = f"<title>{page}</title>{page}"
        data = ("<!doctype html><meta charset=utf-8>" + body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


sv.srv.RequestHandlerClass = H


def state():
    return sv.sp("state")


def active_path(st=None):
    st = st or state()
    return next((urlparse(x["url"]).path if x["url"] else "") for x in st["tabs"] if x["id"] == st["activeID"])


def paths(st=None):
    return [urlparse(x["url"]).path if x["url"] else "" for x in (st or state())["tabs"]]


def select(path):
    sv.sp("select", id=next(x["id"] for x in state()["tabs"] if x["url"] and urlparse(x["url"]).path == path))
    time.sleep(0.4)


def cmd_w():
    sv.cmd({"do": "press", "code": 13, "chars": "w", "mods": ["cmd"]})
    time.sleep(0.8)


def world(on):
    sv.setup(sidebar=True, **{"manifold.closeToNewTab": on})
    sv.launch()
    for p in ["left", "links", "right"]:
        sv.page(p)
    # Whatever empty tab the probe began with goes: the row is the three pages.
    for x in state()["tabs"]:
        if not x["url"]:
            sv.sp("select", id=x["id"]); time.sleep(0.4)
            cmd_w()


def main():
    t = sv.T()
    try:
        world(True)
        select("/links")
        sv.cmd({"do": "tap", "id": state()["activeID"], "selector": "#b1"}); time.sleep(1.2)
        t.ok("the link's page is in front", active_path() == "/front-1", active_path())
        cmd_w()
        t.ok("closed at once: back to the page the link was in", active_path() == "/links", active_path())

        sv.cmd({"do": "tap", "id": state()["activeID"], "selector": "#b1"}); time.sleep(1.2)
        select("/left")
        select("/front-1")
        cmd_w()
        t.ok("closed after another tab: back to the page the link was in", active_path() == "/links", active_path())

        select("/right")
        before = [p for p in paths() if p]
        cmd_w()
        st = state()
        t.ok("a tab no link opened: a new empty tab in front", active_path(st) == "", paths(st))
        t.ok("the other tabs are still there", [p for p in paths(st) if p] == [p for p in before if p != "/right"], paths(st))

        cmd_w()
        st = state()
        t.ok("that empty tab closed: a page in front, no empty tab left", active_path(st) != "" and "" not in paths(st), paths(st))
        sv.finish()

        world(False)
        select("/left")
        cmd_w()
        t.ok("setting off: the tab beside it", active_path() == "/links", active_path())
    finally:
        sv.finish()
        t.done()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
