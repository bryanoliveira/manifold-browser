#!/usr/bin/env python3
"""Links that come together open together (LinkBatch.swift).

With Ask which space for links from other apps on, upstream asks about each
link in turn. Here the links that came with the one asked about go to the
space chosen for it, each in a tab; one that comes later is asked about on
its own; upstream's Tests/link_chooser.py covers the setting off. Build first (`./build.sh`), then `python3 Tests/link_batch.py`. The
app runs hidden, in a world of its own.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import link_chooser as lc  # noqa: E402

sv = lc.sv


def tabs(name): return lc.window_in(lc.windows()["windows"], name).get("tabs", [])


def main():
    t = sv.T()
    try:
        w = lc.seed(t, "batch", False, more={"links.ask": True, "manifold.linksTogether": True})
        for name in ("one", "two", "three"): lc.ask(w.url(name))
        st = lc.chooser()
        t.ok("three links at once: the first is asked about", st.get("url") == w.url("one") and st.get("queued") == 2, st)
        t.ok("and the panel says two more came with it", st.get("address", "").endswith("and 2 more"), st.get("address"))
        st = lc.key(lc.TWO); time.sleep(2)
        t.ok("one choice, and nothing more is asked", st.get("shown") is False, st)
        family = tabs("Family")
        t.ok("all three open in the space chosen, each in a tab", all(w.url(n) in family for n in ("one", "two", "three")), family)

        lc.ask(w.url("early")); time.sleep(2.2); lc.ask(w.url("late"))
        st = lc.chooser()
        t.ok("a link that comes later is not counted with the first", st.get("url") == w.url("early") and "more" not in st.get("address", ""), st)
        st = lc.key(lc.TWO); time.sleep(1)
        t.ok("and is asked about on its own", st.get("url") == w.url("late") and st.get("queued") == 0, st)
        st = lc.key(lc.ESC); time.sleep(0.5)
        t.ok("Esc leaves it unopened", st.get("shown") is False and w.url("late") not in tabs("Family"), st)

    except Exception as error:
        t.ok("the probe ran to the end", False, repr(error))
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
