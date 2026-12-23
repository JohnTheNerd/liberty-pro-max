#!/usr/bin/env python3
"""Prepare ignored, local resources for Xcode. Run only after changing the PC installation."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from ios_push_game import ENTRIES

root = Path(__file__).resolve().parents[1]
src = Path(os.environ["GTAIV_GAME_DIR"]).resolve()
stage = root / "out/iphone"
game = stage / "game"
exe = src / "GTAIV.exe"
if not exe.is_file() or hashlib.sha256(exe.read_bytes()).hexdigest() != "3d90e7c516fa450ca002e5031e62c0f66b404590f33e6cc9793b0da4fffbfd0f":
    sys.exit("Select the PC 1.0.8.0 installation in tools/local.env")
if not all((src / d).is_dir() for d in ("pc", "common")):
    sys.exit("Steam game data is incomplete")
game.mkdir(parents=True, exist_ok=True)
for name in ENTRIES:
    path = src / name
    if not path.exists():
        continue
    # Clone the files on APFS. Do not modify or symlink the Steam installation.
    if not (game / name).exists() and path.stat().st_dev == game.stat().st_dev:
        if subprocess.run(["/bin/cp", "-cR", path, game]).returncode == 0:
            continue
    subprocess.run(["/usr/bin/rsync", "-a", path, str(game) + "/"], check=True)
assets = stage / "Assets.xcassets"
icons = assets / "AppIcon.appiconset"
icons.mkdir(parents=True, exist_ok=True)
subprocess.run([sys.executable, "-I", root / "tools/make_ios_icon.py", src, stage], check=True)
shutil.copyfile(stage / "icon1024.png", icons / "icon1024.png")
shutil.copyfile(stage / "icon1024.png", stage / "LauncherLogo.png")
info = {"version": 1, "author": "xcode"}
(assets / "Contents.json").write_text(json.dumps({"info": info}))
(icons / "Contents.json").write_text(json.dumps({"info": info, "images": [
    {"filename": "icon1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]}))
