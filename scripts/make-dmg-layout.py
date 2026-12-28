"""Where Finder puts the icons in the disk image, saved as Resources/DiskImage/layout.dsstore.

Only needed after changing the numbers below or renaming the volume. From the project root:

  python3 -m venv .build/layout && .build/layout/bin/pip install ds_store==1.3.1 mac_alias==2.2.2
  .build/layout/bin/python scripts/make-dmg-layout.py

The saved layout points at the picture on a volume called Legroom, so release.sh has to use that name.
"""
import os
import shutil
import subprocess
import tempfile

from ds_store import DSStore
from mac_alias import Alias, Bookmark

VOLUME = "/Volumes/Legroom"

# Finder ignores the bookmarks mac_alias makes itself, so macOS makes this one.
BOOKMARK = """
import Foundation
let bookmark = try URL(fileURLWithPath: CommandLine.arguments[1]).bookmarkData()
FileHandle.standardOutput.write(bookmark)
"""
FOLDER = "Resources/DiskImage"


def alias(picture):
    made = Alias.for_file(picture)
    made.volume.disk_image_alias = None  # It names the temporary image.
    return made.to_bytes()


def bookmark(picture, work):
    script = os.path.join(work, "bookmark.swift")
    with open(script, "w") as file:
        file.write(BOOKMARK)
    made = subprocess.run(["swift", script, picture], check=True, capture_output=True).stdout
    # Keep only what describes the picture. The rest names this Mac's disk and the temporary image.
    contents = dict(Bookmark.from_bytes(made).tocs)[1]
    keep = {0x1004, 0x1005, 0x1010, 0x1040, 0x2000, 0x2002, 0x2005, 0x2010, 0x2011, 0x2012, 0x2013, 0x2020}
    return Bookmark([(1, {key: value for key, value in contents.items() if key in keep})])


if os.path.exists(VOLUME):
    raise SystemExit(f"Eject {VOLUME} first.")

with tempfile.TemporaryDirectory() as work:
    image = os.path.join(work, "layout.dmg")
    subprocess.run(["hdiutil", "create", "-quiet", "-size", "10m", "-fs", "HFS+", "-volname", "Legroom", image], check=True)
    subprocess.run(["hdiutil", "attach", "-quiet", "-nobrowse", "-noautoopen", image], check=True)
    try:
        os.mkdir(f"{VOLUME}/.background")
        picture = f"{VOLUME}/.background/background.tiff"
        shutil.copy(f"{FOLDER}/background.tiff", picture)
        layout = os.path.join(work, "layout")
        with DSStore.open(layout, "w+") as store:
            store["."]["vSrn"] = ("long", 1)
            store["."]["bwsp"] = {
                "WindowBounds": "{{240, 240}, {640, 428}}",
                "ShowSidebar": False, "ContainerShowSidebar": False, "ShowToolbar": False,
                "ShowTabView": False, "ShowStatusBar": False, "ShowPathbar": False, "SidebarWidth": 0,
            }
            store["."]["icvp"] = {
                "viewOptionsVersion": 1, "arrangeBy": "none", "iconSize": 128.0, "textSize": 13.0,
                "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0,
                "labelOnBottom": True, "showIconPreview": True, "showItemInfo": False,
                "backgroundType": 2, "backgroundImageAlias": alias(picture),
                "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
            }
            store["."]["pBBk"] = bookmark(picture, work)
            store["."]["icvl"] = ("type", b"icnv")
            store["Legroom.app"]["Iloc"] = (160, 208)
            store["Applications"]["Iloc"] = (480, 208)
            # Out of sight for people who show hidden files.
            for name in [".background", ".DS_Store", ".fseventsd", ".Trashes"]:
                store[name]["Iloc"] = (160, 900)
        shutil.copy(layout, f"{FOLDER}/layout.dsstore")
    finally:
        subprocess.run(["hdiutil", "detach", "-quiet", VOLUME], check=True)
