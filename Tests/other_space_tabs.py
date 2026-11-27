#!/usr/bin/env python3
"""The field offers open tabs of every space (Sources/Search/OtherSpaceTabs.swift).

Build first (`./build.sh`), then `python3 Tests/other_space_tabs.py`. A hidden
probe in a world of its own, with ⌘T finds your open tabs on, has three
spaces: Home on screen, Work with a page and put aside, and Saved, which no
window opens in the run, its page only in its file. Checked:
- ⌘T's field offers Work's page, saying its space, and Return goes to Work
  and to that tab;
- ⌘K offers Saved's page from its file, and taking it goes to Saved, on
  that page;
- the space on screen's own tab still comes first.
"""
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("other-space-tabs")
HOME = "00000000-0000-0000-0000-000000000001"
SAVED = "5A7ED000-0000-4000-8000-000000000006"


def press(code, chars):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": ["cmd"], "letgo": True})
    time.sleep(0.8)


def type_in(text):
    sv.cmd({"do": "field", "text": text, "type": True})
    time.sleep(0.6)
    return sv.cmd({"do": "suggest"})


def space_name():
    return sv.cmd({"do": "space", "action": "shared"})["windows"][0]["space"]


def active_url():
    st = sv.sp("state")
    return next((x["url"] for x in st["tabs"] if x["id"] == st["activeID"]), "")


def main():
    t = sv.T()
    try:
        sv.setup(spaces=True, **{"newtab.floating": True, "newtab.arc": True})
        Path(sv.SUPPORT).mkdir(parents=True, exist_ok=True)
        Path(f"{sv.SUPPORT}/spaces.json").write_text(json.dumps([
            {"id": HOME, "name": "Home", "colour": 0}, {"id": SAVED, "name": "Saved", "colour": 1}]))
        Path(f"{sv.SUPPORT}/session-{SAVED}.json").write_text(json.dumps({"active": 0, "splits": [], "tabs": [
            {"url": f"{sv.BASE}/kettle-saved", "title": "kettle-saved", "muted": False}]}))
        sv.launch()
        sv.page("kettle-home")
        sv.cmd({"do": "space", "action": "new", "name": "Work"})
        time.sleep(1)
        sv.page("kettle-work")
        sv.cmd({"do": "space", "action": "go", "index": 1})
        time.sleep(1)
        # Another tab in front: the one the field is raised over is never offered.
        b = sv.page("bravo")
        sv.sp("select", id=b)
        time.sleep(0.5)
        t.ok("on Home", space_name() == "Home", space_name())

        press(17, "t")
        s = type_in("kettle")
        rows = [(o[1], o[2].rsplit("/", 1)[-1], o[0]) for o in s["offers"]]
        t.ok("⌘T: Home's own tab first", rows and rows[0][:2] == ("open", "kettle-home"), rows)
        t.ok("…then Work's and Saved's pages, as open tabs",
             ("open", "kettle-work") in [r[:2] for r in rows] and ("open", "kettle-saved") in [r[:2] for r in rows], rows)
        s = type_in("kettle-w")
        t.ok("⌘T: Work's page picked as you type", s["picked"] == 0 and s["offers"][0][2].endswith("/kettle-work"), s["offers"])
        sv.cmd({"do": "suggest", "action": "go"})
        time.sleep(1)
        t.ok("Return goes to Work", space_name() == "Work", space_name())
        t.ok("…on that tab, not a second copy", active_url().endswith("/kettle-work")
             and sum(1 for x in sv.sp("state")["tabs"] if x["url"].endswith("/kettle-work")) == 1, sv.sp("state")["tabs"])

        press(40, "k")
        s = type_in("kettle-s")
        found = [i for i, o in enumerate(s["offers"]) if o[1] == "open" and o[2].endswith("/kettle-saved")]
        t.ok("⌘K offers Saved's page, from its file", found, s["offers"])
        if found:
            sv.cmd({"do": "suggest", "action": "take", "index": found[0]})
            time.sleep(1)
            t.ok("taking it goes to Saved", space_name() == "Saved", space_name())
            t.ok("…on that page", active_url().endswith("/kettle-saved"), active_url())
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
