#!/usr/bin/env python3
"""Launch an isolated server and run the Dart-to-Go integration test."""
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
GO = shutil.which('go') or str(ROOT / '.tools/go/bin/go')
DART = shutil.which('dart') or str(ROOT / '.tools/flutter/bin/dart')
env = dict(os.environ, GOCACHE=str(ROOT / '.cache/go-build'), PUB_CACHE=str(ROOT / '.cache/pub'))
with tempfile.TemporaryDirectory(prefix='clipbridge-smoke-') as directory:
    binary = Path(directory) / 'server'
    subprocess.run([GO, 'build', '-o', str(binary), '.'], cwd=ROOT / 'server', env=env, check=True)
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        port = probe.getsockname()[1]
    database = Path(directory) / 'db.json'
    server_env = dict(env, CLIPBRIDGE_ADDR=f'127.0.0.1:{port}', CLIPBRIDGE_DB=str(database))
    process = subprocess.Popen([str(binary)], env=server_env, stdout=subprocess.DEVNULL)
    try:
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        for attempt in range(50):
            try:
                with opener.open(f'http://127.0.0.1:{port}/healthz', timeout=1):
                    break
            except OSError:
                time.sleep(.1)
        else:
            raise RuntimeError('Test server did not start')
        subprocess.run([DART, 'run', 'tool/smoke_sync.dart', f'http://127.0.0.1:{port}'],
                       cwd=ROOT / 'client', env=env, check=True, timeout=120)
        saved = database.read_text()
        assert 'SMOKE_SECRET' not in saved and 'SMOKE_PHONE_SECRET' not in saved
        assert json.loads(saved)['version'] == 1
        print('PASS: persistent database contains ciphertext only.')
    finally:
        process.terminate()
        try:
            process.wait(timeout=8)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
