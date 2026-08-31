#!/usr/bin/env python3
"""Explicit user-run installer: desktop launcher + optional GNOME integration."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description='Install ClipBridge launcher and GNOME clipboard companion for the current user')
parser.add_argument('--bundle', type=Path, default=ROOT / 'client/build/linux/x64/release/bundle')
args = parser.parse_args()
bundle = args.bundle.resolve()
binary = bundle / 'clipbridge'
if not binary.is_file():
    parser.error(f'Build the Linux client first; executable not found: {binary}')
data_home = Path(os.environ.get('XDG_DATA_HOME', str(Path.home() / '.local/share')))
target = data_home / 'gnome-shell/extensions/clipbridge@local'
target.mkdir(parents=True, exist_ok=True)
shutil.copytree(ROOT / 'platform/gnome/clipbridge@local', target, dirs_exist_ok=True)
subprocess.run(['glib-compile-schemas', '--strict', str(target / 'schemas')], check=True)

def quoted_exec(path):
    value = str(path)
    for character in ['\\', '"', '`', '$']:
        value = value.replace(character, '\\' + character)
    return '"' + value + '"'

applications = data_home / 'applications'
applications.mkdir(parents=True, exist_ok=True)
launcher = applications / 'io.clipbridge.clipbridge.desktop'
launcher.write_text(f'''[Desktop Entry]
Type=Application
Name=ClipBridge
Comment=Shared clipboard for your devices
Exec={quoted_exec(binary)}
Icon={bundle / 'data/flutter_assets/assets/tray.png'}
Terminal=false
Categories=Utility;
StartupWMClass=io.clipbridge.clipbridge
''')
print(f'Installed launcher: {launcher}')
print(f'Installed companion: {target}')
print('Log out and back in if this is a new GNOME extension, then run:')
print('  gnome-extensions enable clipbridge@local')
print('Enabling this extension allows reading newly copied text while ClipBridge sync is on.')
print('Disable at any time: gnome-extensions disable clipbridge@local')
