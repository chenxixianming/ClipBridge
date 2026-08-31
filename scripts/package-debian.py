#!/usr/bin/env python3
"""Package a prebuilt Flutter Linux bundle and Go server; never touches live services."""
from pathlib import Path
import os
import shutil
import subprocess

root = Path(__file__).resolve().parents[1]
dist = root / 'dist'
stage = dist / 'debian-stage'
version = '0.2.0'
if stage.exists():
    shutil.rmtree(stage)
app = stage / 'opt/clipbridge'
shutil.copytree(root / 'client/build/linux/x64/release/bundle', app)
shutil.copy2(dist / 'clipbridge-server-lan-linux-x64', app / 'clipbridge-server')
shutil.copy2(root / 'scripts/start-lan-server.sh', app / 'start-lan-server')
(app / 'start-lan-server').chmod(0o755)
subprocess.run(['python3', str(root / 'scripts/package-gnome.py')], check=True)
shutil.copy2(dist / 'clipbridge@local.shell-extension.zip', app)

def write(path, text, mode=0o644):
    target = stage / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text)
    target.chmod(mode)

write('usr/bin/clipbridge', '#!/bin/sh\nexec /opt/clipbridge/clipbridge "$@"\n', 0o755)
write('usr/bin/clipbridge-lan-server', '#!/bin/sh\nexec /opt/clipbridge/start-lan-server "$@"\n', 0o755)
write('usr/share/applications/io.clipbridge.clipbridge.desktop', '''[Desktop Entry]
Type=Application
Name=ClipBridge
Comment=Shared clipboard on your own LAN
Exec=clipbridge
Icon=/opt/clipbridge/data/flutter_assets/assets/tray.png
Terminal=false
Categories=Utility;
StartupWMClass=io.clipbridge.clipbridge
''')
write('usr/share/applications/io.clipbridge.lan-server.desktop', '''[Desktop Entry]
Type=Application
Name=ClipBridge LAN Server
Comment=Start a private LAN clipboard server
Exec=clipbridge-lan-server
Terminal=true
Categories=Utility;Network;
''')
for name in ['USER_GUIDE.md', 'RELEASE_NOTES.md']:
    write('usr/share/doc/clipbridge/' + name, (root / 'docs' / name).read_text())
size = sum(p.stat().st_size for p in stage.rglob('*') if p.is_file()) // 1024
write('DEBIAN/control', f'''Package: clipbridge
Version: {version}
Section: utils
Priority: optional
Architecture: amd64
Maintainer: ClipBridge Project
Installed-Size: {size}
Depends: libc6 (>= 2.41), libstdc++6 (>= 14), libgtk-3-0t64, libsecret-1-0, libkeybinder-3.0-0, libayatana-appindicator3-1, libglib2.0-0t64, util-linux
Recommends: gnome-keyring
Description: Private LAN clipboard sharing for your own devices
 Includes the desktop client and an optional user-run LAN server.
 Built for Debian 13 amd64. No service or firewall change is made on install.
''')
output = dist / f'ClipBridge-{version}-debian13-amd64.deb'
subprocess.run(['dpkg-deb', '--root-owner-group', '--build', str(stage), str(output)], check=True)
print(output)
