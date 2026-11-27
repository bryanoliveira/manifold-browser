#!/usr/bin/env python3
"""Google Scholar PDF Reader draws papers, and opens them after a pause
(Sources/Search/ScholarReader.swift and FramedWorkerKeepalive.swift), in a
hidden probe.

Build first (`./build.sh`), then `python3 Tests/scholar_reader.py`. Needs the
network: the extension comes from the Chrome Web Store, and a real paper from
arXiv. About a minute and a half.

The reader is a page of the extension framed in the PDF's tab. It frames a
loader of its own, which reads the PDF with PDF.js and draws its pages. When
any of that fails, the reader shows "Failed to load PDF document" and offers
Chrome's viewer. Version 0.5.4 failed on every PDF, because the package was no
longer recognised and its loader went unmended. So a paper counts as open only
when the reader's frame has page 1 drawn: a canvas with ink on it, and the
page's words in its text layer. The bench's "frames" action reads inside that
frame, which `eval` can't reach.

The reader also draws nothing until the extension's worker tells it which PDF
it is in. WebKit stops an idle worker after half a minute, and one started
again while such a frame is open has no extension APIs (WebKit runs the frame
in the website's process). The worker was dead from then on, and every PDF
opened after a pause was a blank page. What is checked, with papers served by
the probe:

- the extension installs and loads;
- a small one-font PDF opens in the reader, which asks Scholar whether you are
  signed in, and draws page 1;
- a real paper (15 pages, 2 MB, many fonts, from arXiv) has page 1 drawn too;
- after 45 idle seconds with that paper still open, another paper opens in
  the reader too, and the extension has no worker error.

When a paper isn't drawn, the reader's own reason is printed: the package's
reader is mended to tell it (ScholarReader.told).
"""
import json
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("scholar-reader")
SCHOLAR = "dahenjhkoodjbpjheillcadbppiidmhp"
IDLE = 45
PAPER = "https://arxiv.org/pdf/1706.03762v7"  # "Attention Is All You Need"

with tempfile.TemporaryDirectory() as d:
    text = Path(d) / "paper.txt"
    text.write_text("A paper for the reader\n\n" + "A line of the paper.\n" * 120)
    SMALL = subprocess.check_output(["cupsfilter", "-m", "application/pdf", str(text)], stderr=subprocess.DEVNULL)
try:
    with urllib.request.urlopen(urllib.request.Request(PAPER, headers={"User-Agent": "Mozilla/5.0"}), timeout=60) as r:
        REAL = r.read()
except Exception as e:
    REAL = b""
    print(f"       couldn't fetch {PAPER}: {e}")

serve = sv.H.do_GET


def do_GET(self):
    """A .pdf address is the small paper; /pdf?id=… is the real one, served
    as OpenReview serves its papers."""
    body = SMALL if self.path.endswith(".pdf") else REAL if self.path.startswith("/pdf?") else None
    if body is None:
        return serve(self)
    self.send_response(200)
    self.send_header("Content-Type", "application/pdf")
    self.send_header("Content-Length", str(len(body)))
    self.end_headers()
    self.wfile.write(body)


sv.H.do_GET = do_GET

# In the reader's frame: whether it failed, how many canvases it has, whether
# one has ink (a dark pixel), and its words.
LOOK = """(() => {
  if (!location.pathname.endsWith("/reader.html")) return "";
  const canvases = [...document.querySelectorAll("canvas")].filter((c) => c.width > 0 && c.height > 0);
  let ink = false;
  for (const c of canvases) {
    try {
      // Copied into a canvas of its own: the reader's may hold a bitmap
      // context, whose pixels can't be read in place.
      const copy = document.createElement("canvas");
      copy.width = c.width; copy.height = c.height;
      const g = copy.getContext("2d");
      g.drawImage(c, 0, 0);
      const data = g.getImageData(0, 0, c.width, c.height).data;
      for (let i = 0; i < data.length && !ink; i += 4 * 7) ink = data[i + 3] > 0 && data[i] < 128;
    } catch (e) {}
  }
  const words = document.body ? document.body.innerText : "";
  return JSON.stringify({ failed: words.includes("Failed to load PDF document"), canvases: canvases.length, ink, words });
})()"""


def scholar():
    return next((x for x in sv.cmd({"do": "extensions"})["extensions"] if x["id"] == SCHOLAR), None)


def readers():
    """How many times a reader has started: each asks Scholar, once, whether
    you are signed in (gsr_login), whatever Scholar answers."""
    trace = sv.cmd({"do": "ext-fetches"}).get("trace", [])
    return sum(1 for e in trace if "gsr_login" in (e.get("native") or ""))


def opened(name, seconds=20):
    """The tab opened at `name`, and whether its reader started."""
    before = readers()
    tab = sv.cmd({"do": "open", "url": f"{sv.BASE}/{name}"})["id"]
    end = time.time() + seconds
    while time.time() < end:
        if readers() > before: return tab, True
        time.sleep(0.5)
    return tab, False


def reader(tab):
    """What LOOK found in the tab's reader frame, or None without one."""
    for f in sv.cmd({"do": "space", "action": "frames", "id": tab, "js": LOOK}).get("frames", []):
        if f.get("value"): return json.loads(f["value"])
    return None


def drawn(tab, words, seconds=30):
    """Whether the reader in `tab` drew page 1, whose text has `words`, and
    what it showed last."""
    seen, end = None, time.time() + seconds
    while time.time() < end:
        time.sleep(1)
        seen = reader(tab) or seen
        if seen and (seen["failed"] or (seen["canvases"] and seen["ink"] and words in seen["words"])): break
    ok = bool(seen and not seen["failed"] and seen["canvases"] and seen["ink"] and words in seen["words"])
    if not ok:
        print("       the reader showed:", seen and {**seen, "words": seen["words"][:200]})
        told = [e for e in scholar()["reported"] if e.startswith("reader: the paper didn't load")]
        if told: print("      ", told[-1])
    return ok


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
        tab, started = opened("first-paper.pdf")
        t.ok("a paper opens in the reader", started)
        t.ok("and the reader draws its page 1", drawn(tab, "A paper for the reader"))
        t.ok(f"a real paper ({len(REAL) // 1000} kB, served at /pdf?id=…) has its page 1 drawn in the reader",
             REAL and drawn(opened("pdf?id=x")[0], "Attention Is All You Need"))
        time.sleep(IDLE)
        tab, started = opened("second-paper.pdf")
        t.ok(f"after {IDLE} idle seconds, with that paper still open, another opens in the reader", started)
        t.ok("and is drawn", drawn(tab, "A paper for the reader"))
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
