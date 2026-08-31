#!/usr/bin/env python3
"""Install per-user server service and graphical-session client autostart."""
import os
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
server = root / 'dist/clipbridge-server-linux-x64'
client = root / 'dist/ClipBridge-linux-x64/clipbridge'
for binary in (server, client):
    if not binary.is_file():
        raise SystemExit(f'Missing release binary: {binary}')

def systemd_quote(value):
    return '"' + str(value).replace('\\', '\\\\').replace('"', '\\"').replace('%', '%%') + '"'

def desktop_quote(value):
    result = str(value).replace('%', '%%')
    for char in ('\\', '"', '`', '$'):
        result = result.replace(char, '\\' + char)
    return '"' + result + '"'

config = Path(os.environ.get('XDG_CONFIG_HOME', str(Path.home() / '.config')))
units = config / 'systemd/user'
units.mkdir(parents=True, exist_ok=True)
unit = units / 'clipbridge-server.service'
unit.write_text(f'''[Unit]
Description=ClipBridge local clipboard sync server

[Service]
Type=simple
ExecStart={systemd_quote(server)}
Environment="CLIPBRIDGE_ADDR=127.0.0.1:8787"
Environment={systemd_quote('CLIPBRIDGE_DB=' + str(root / 'data/clipbridge.json'))}
Restart=on-failure
RestartSec=3
UMask=0077
NoNewPrivileges=true

[Install]
WantedBy=default.target
''')
autostart = config / 'autostart'
autostart.mkdir(parents=True, exist_ok=True)
launcher = autostart / 'io.clipbridge.clipbridge.desktop'
launcher.write_text(f'''[Desktop Entry]
Type=Application
Name=ClipBridge
Comment=Open shared clipboard on desktop login
Exec={desktop_quote(client)}
TryExec={client}
Terminal=false
StartupWMClass=io.clipbridge.clipbridge
X-GNOME-Autostart-enabled=true
''')
subprocess.run(['systemd-analyze', '--user', 'verify', str(unit)], check=True)
subprocess.run(['systemctl', '--user', 'daemon-reload'], check=True)
# Enable only: an existing manually launched server must be stopped before start.
subprocess.run(['systemctl', '--user', 'enable', 'clipbridge-server.service'], check=True)
print(f'Installed: {unit}')
print(f'Installed: {launcher}')
