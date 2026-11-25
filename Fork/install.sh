#!/bin/sh
# Manifold: put build/Manifold.app in /Applications without quitting the
# Manifold that runs from there. The new copy is staged beside the old one and
# the two folders are swapped in one step (renamex_np with RENAME_SWAP), so the
# running app keeps its files until it is quit, and opens as the new build next
# time. The old copy is left in the staging folder until the next install.
set -e
root="$(cd "$(dirname "$0")/.." && pwd)"
stage="/Applications/.manifold-staging"
rm -rf "$stage"
mkdir "$stage"
ditto "$root/build/Manifold.app" "$stage/Manifold.app"
if [ -d /Applications/Manifold.app ]; then
  python3 -c 'import ctypes, sys
libc = ctypes.CDLL(None, use_errno=True)
if libc.renamex_np(b"/Applications/.manifold-staging/Manifold.app", b"/Applications/Manifold.app", 2) != 0:
    sys.exit("swap failed")'
else
  mv "$stage/Manifold.app" /Applications/Manifold.app
fi
codesign --verify --deep --strict /Applications/Manifold.app
echo "installed build $(defaults read /Applications/Manifold.app/Contents/Info CFBundleVersion)"
