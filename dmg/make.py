# python dmg/make.py "build/Sit Upright.app" build/Sit-Upright.dmg
# dmgbuild points Finder to the background the old way only (an alias). Newer Finders also want a bookmark.
import os, plistlib, subprocess, sys
import dmgbuild
from ds_store import DSStore
from mac_alias import Bookmark

app, out = sys.argv[1:]
first, work = out + ".first.dmg", out + ".rw.dmg"
for f in (first, work, out):
    if os.path.exists(f): os.remove(f)
dmgbuild.build_dmg(first, "Sit Upright", "dmg/settings.py", defines={"app": app})
subprocess.check_call(["hdiutil", "convert", first, "-format", "UDRW", "-o", work, "-quiet"])
info = plistlib.loads(subprocess.check_output(["hdiutil", "attach", work, "-nobrowse", "-readwrite", "-noautoopen", "-plist"]))
mount = next(e["mount-point"] for e in info["system-entities"] if "mount-point" in e)
try:
    assert mount == "/Volumes/Sit Upright", f"Eject the other Sit Upright disk first ({mount})"
    with DSStore.open(os.path.join(mount, ".DS_Store"), "r+") as d:
        d["."]["pBBk"] = Bookmark.for_file(os.path.join(mount, ".background.tiff"))
finally:
    subprocess.check_call(["hdiutil", "detach", mount, "-quiet"])
subprocess.check_call(["hdiutil", "convert", work, "-format", "ULMO", "-o", out, "-quiet"])   # smallest, macOS 10.15 and later
os.remove(first)
os.remove(work)
