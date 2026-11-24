#!/usr/bin/env python3
"""Google Scholar PDF Reader opens papers after a pause (Sources/Search/
FramedWorkerKeepalive.swift and ScholarReader.swift), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/scholar_reader.py`. Needs the
network: the extension comes from the Chrome Web Store. About a minute and a half.

The reader is a page of the extension framed in the PDF's tab, and it draws
nothing until the extension's worker tells it which PDF it is in. WebKit
stops an idle worker after half a minute, and one started again while such a
frame is open has no extension APIs (WebKit runs the frame in the website's
process). The worker was dead from then on, and every PDF opened after a
pause was a blank page. What is checked, with papers served by the probe:

- the extension installs and loads;
- a paper opens in the reader: the reader starts, and asks Scholar whether
  you are signed in;
- after 45 idle seconds with that paper still open, another paper opens in
  the reader too, and the extension has no worker error.
"""
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("scholar-reader")
SCHOLAR = "dahenjhkoodjbpjheillcadbppiidmhp"
IDLE = 45

with tempfile.TemporaryDirectory() as d:
    text = Path(d) / "paper.txt"
    text.write_text("A paper for the reader\n\n" + "A line of the paper.\n" * 120)
    PDF = subprocess.check_output(["cupsfilter", "-m", "application/pdf", str(text)], stderr=subprocess.DEVNULL)

serve = sv.H.do_GET


def do_GET(self):
    if not self.path.endswith(".pdf"):
        return serve(self)
    self.send_response(200)
    self.send_header("Content-Type", "application/pdf")
    self.send_header("Content-Length", str(len(PDF)))
    self.end_headers()
    self.wfile.write(PDF)


sv.H.do_GET = do_GET


def scholar():
    return next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["id"] == SCHOLAR), None)


def readers():
    """How many times a reader has started: each asks Scholar, once, whether
    you are signed in (gsr_login), whatever Scholar answers."""
    trace = sv.cmd({"do": "ext-fetches"}).get("trace", [])
    return sum(1 for e in trace if "gsr_login" in (e.get("native") or ""))


def opened(name, seconds=20):
    before = readers()
    sv.cmd({"do": "open", "url": f"{sv.BASE}/{name}"})
    end = time.time() + seconds
    while time.time() < end:
        if readers() > before: return True
        time.sleep(0.5)
    return False


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        sv.cmd({"do": "ext-answer", "answer": "yes"})
        sv.cmd({"do": "ext-add", "id": SCHOLAR, "yes": True})
        ext = None
        for _ in range(180):
            ext = scholar()
            if ext and ext["loaded"]: break
            time.sleep(0.5)
        t.ok("Scholar PDF Reader installs from the Chrome Web Store and loads", ext and ext["loaded"], ext)
        if not (ext and ext["loaded"]): return
        print(f"       {ext.get('version', '')}")
        time.sleep(2)
        t.ok("a paper opens in the reader", opened("first-paper.pdf"))
        time.sleep(IDLE)
        t.ok(f"after {IDLE} idle seconds, with that paper still open, another opens in the reader", opened("second-paper.pdf"))
        ext = scholar()
        # A worker started again with no extension APIs: WebKit's error, and
        # the note Manifold leaves as it restarts the extension for it.
        dead = [e for e in ext["errors"] + ext["reported"] if "background content failed" in e or "worker failed to start" in e]
        t.ok("and its worker never failed to start", not dead, ext)
    finally:
        sv.finish()
        t.done()


if __name__ == "__main__":
    main()
