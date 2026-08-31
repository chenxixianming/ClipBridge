#!/usr/bin/env python3
"""Install a user cloudflared service using a token read without terminal echo."""
import argparse
import getpass
import os
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
binary = root / '.tools/cloudflared'
if not binary.is_file():
    raise SystemExit('Missing .tools/cloudflared; install and verify it first.')

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--prepare', action='store_true', help='Install and validate the unit without credentials or starting it')
args = parser.parse_args()

config = Path(os.environ.get('XDG_CONFIG_HOME', str(Path.home() / '.config')))
private = config / 'clipbridge'
private.mkdir(parents=True, exist_ok=True, mode=0o700)
os.chmod(private, 0o700)
token_file = private / 'cloudflared.token'
if not args.prepare:
    if not sys.stdin.isatty():
        raise SystemExit('Run this script in your own interactive terminal; do not pass tokens in command arguments.')
    token = getpass.getpass('Paste only the Cloudflare tunnel token (input is hidden): ').strip()
    if len(token) < 80 or any(character.isspace() for character in token):
        raise SystemExit('The value does not look like one Cloudflare tunnel token.')
    fd, temporary_name = tempfile.mkstemp(prefix='.cloudflared-token-', dir=private)
    temporary = Path(temporary_name)
    try:
        with os.fdopen(fd, 'w') as output:
            output.write(token)
        temporary.replace(token_file)
    finally:
        temporary.unlink(missing_ok=True)

def quote(value):
    return '"' + str(value).replace('\\', '\\\\').replace('"', '\\"').replace('%', '%%') + '"'

units = config / 'systemd/user'
units.mkdir(parents=True, exist_ok=True)
unit = units / 'clipbridge-tunnel.service'
unit.write_text(f'''[Unit]
Description=ClipBridge Cloudflare Tunnel
After=network-online.target clipbridge-server.service
Wants=network-online.target clipbridge-server.service

[Service]
Type=simple
ExecStart={quote(binary)} tunnel --no-autoupdate --loglevel warn --metrics 127.0.0.1:20241 run --token-file {quote(token_file)}
Restart=on-failure
RestartSec=5
NoNewPrivileges=true
UMask=0077

[Install]
WantedBy=default.target
''')
subprocess.run(['systemd-analyze', '--user', 'verify', str(unit)], check=True)
subprocess.run(['systemctl', '--user', 'daemon-reload'], check=True)
print(f'Installed {unit}')
if args.prepare:
    print('Prepared only: no tunnel credential, DNS change or public connection created.')
else:
    subprocess.run(['systemctl', '--user', 'enable', 'clipbridge-tunnel.service'], check=True)
    subprocess.run(['systemctl', '--user', 'restart', 'clipbridge-tunnel.service'], check=True)
    print('Token stored with mode 0600 outside the repository; tunnel service started.')
    print('Check Cloudflare for Healthy status. Process startup alone does not prove public connectivity.')
