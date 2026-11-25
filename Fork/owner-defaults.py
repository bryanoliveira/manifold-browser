#!/usr/bin/env python3
"""The fork owner's own settings, made Manifold's defaults.

Manifold's defaults are its owner's: whatever the owner has chosen in
Settings is what a fresh Manifold starts with. This script reads the
settings of the Manifold on this Mac (`defaults export io.szero.manifold`)
and writes the ones that are preferences into
Sources/Search/ManifoldOwnerDefaults.swift, which ManifoldDefaults registers
over its own. It runs before every commit (Fork/hooks/pre-commit; turn the
hook on once with `git config core.hooksPath Fork/hooks`).

    python3 Fork/owner-defaults.py           write the file, say what changed
    python3 Fork/owner-defaults.py --check   say what would change, write nothing

What is taken: a key the app reads as a setting (a `forKey: "..."` in
Prefs.swift, or a fork file's `static let key`), holding a yes/no, a number
or a short word. What is left out, since the repository is public: any text
that holds an address, a path or an email, and the keys below that record
state or that must stay off (DENY). A Mac without Manifold's settings leaves
the file as it is.
"""
import glob
import os
import plistlib
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Sources/Search/ManifoldOwnerDefaults.swift")
DOMAIN = "io.szero.manifold"

# State the app records about itself, switches that must be turned on by
# hand each time, and settings whose default belongs to a fork feature.
DENY = {
    "welcomed", "sidebar.settled", "passkeys.entitled", "passkeys.for", "passkeys",
    "bench", "agents",
    # Upstream's "Same tabs in every window": off while the fork's One page
    # in every window is on (Prefs.swift), and never a default.
    "tabs.mirror",
    # The pins' glyph can't be registered (ManifoldDefaults.glyph).
    "glyph",
}
PERSONAL = re.compile(r"://|@|^/|^~")


def setting_keys():
    keys = set()
    prefs = open(os.path.join(ROOT, "Sources/Search/Prefs.swift")).read()
    keys |= set(re.findall(r'forKey:\s*"([^"]+)"', prefs))
    keys |= set(re.findall(r'Key\s*=\s*"([^"]+)"', prefs))
    for path in glob.glob(os.path.join(ROOT, "Sources/Search/*.swift")):
        keys |= set(re.findall(r'static let key\s*=\s*"(manifold\.[^"]+)"', open(path).read()))
    return keys


def owner_settings():
    run = subprocess.run(["defaults", "export", DOMAIN, "-"], capture_output=True)
    if run.returncode != 0 or not run.stdout:
        return None
    saved = plistlib.loads(run.stdout)
    keys = setting_keys()
    out = {}
    for key, value in saved.items():
        if key not in keys or key in DENY:
            continue
        if isinstance(value, bool) or isinstance(value, (int, float)):
            out[key] = value
        elif isinstance(value, str) and len(value) <= 40 and not PERSONAL.search(value):
            out[key] = value
    return out


def swift(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(values):
    lines = [
        "// Manifold: its owner's settings, Manifold's defaults (ManifoldDefaults).",
        "// Written by Fork/owner-defaults.py before every commit, from the",
        "// settings of the Manifold on the owner's Mac. Change a setting in",
        "// Manifold, not here.",
        "",
        "enum ManifoldOwnerDefaults {",
        "    nonisolated static let values: [String: Any] = [",
    ]
    lines += [f'        "{key}": {swift(values[key])},' for key in sorted(values)]
    lines += ["    ]", "}", ""]
    return "\n".join(lines)


def main():
    values = owner_settings()
    if values is None:
        print("no Manifold settings on this Mac: the owner's defaults stay as they are")
        return
    text = render(values)
    old = open(OUT).read() if os.path.exists(OUT) else ""
    if text == old:
        print("the owner's defaults are up to date")
        return
    was = set(re.findall(r'^        "([^"]+)": (.*),$', old, re.M))
    now = set(re.findall(r'^        "([^"]+)": (.*),$', text, re.M))
    for key, value in sorted(now - was):
        print(f"  {key} = {value}")
    for key, value in sorted(was - now):
        if key not in dict(now):
            print(f"  {key} no longer set")
    if "--check" in sys.argv:
        return
    open(OUT, "w").write(text)
    print(f"wrote {os.path.relpath(OUT, ROOT)}")


if __name__ == "__main__":
    main()
