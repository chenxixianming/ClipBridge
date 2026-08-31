#!/usr/bin/env python3
"""Native Flutter test in a private X display, D-Bus session and keyring."""
import os
from pathlib import Path
import selectors
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]

def inside():
    env = dict(os.environ)
    sandbox = Path(env['CLIPBRIDGE_NATIVE_TEST_DIR'])
    processes = []
    logs = []
    try:
        xvfb = shutil.which('Xvfb') or str(ROOT / '.tools/native-test/root/usr/bin/Xvfb')
        log = (sandbox / 'xvfb.log').open('w'); logs.append(log)
        display = subprocess.Popen([xvfb, '-displayfd', '1', '-screen', '0', '1280x900x24', '-nolisten', 'tcp', '-noreset'],
                                   stdout=subprocess.PIPE, stderr=log, text=True, env=env)
        processes.append(display)
        with selectors.DefaultSelector() as selector:
            selector.register(display.stdout, selectors.EVENT_READ)
            if not selector.select(timeout=10):
                raise RuntimeError('Isolated X server did not start')
            number = display.stdout.readline().strip()
        if not number.isdigit():
            raise RuntimeError((sandbox / 'xvfb.log').read_text())
        env['DISPLAY'] = ':' + number
        env.pop('WAYLAND_DISPLAY', None)
        if env.get('CLIPBRIDGE_TEST_WAYLAND') == '1':
            extensions = Path(env['XDG_DATA_HOME']) / 'gnome-shell/extensions/clipbridge@local'
            shutil.copytree(ROOT / 'platform/gnome/clipbridge@local', extensions)
            subprocess.run(['glib-compile-schemas', str(extensions / 'schemas')], env=env, check=True)
            applications = Path(env['XDG_DATA_HOME']) / 'applications'
            applications.mkdir(parents=True, exist_ok=True)
            binary = ROOT / 'client/build/linux/x64/debug/bundle/clipbridge'
            (applications / 'io.clipbridge.clipbridge.desktop').write_text(
                f'[Desktop Entry]\nType=Application\nName=ClipBridge\nExec="{binary}"\nStartupWMClass=io.clipbridge.clipbridge\n')
            subprocess.run(['gsettings', 'set', 'org.gnome.shell', 'enabled-extensions', "['clipbridge@local']"], env=env, check=True)
            subprocess.run(['gsettings', 'set', 'org.gnome.desktop.interface', 'enable-animations', 'false'], env=env, check=True)
            log = (sandbox / 'gnome-shell.log').open('w'); logs.append(log)
            shell = subprocess.Popen(['gnome-shell', '--nested', '--wayland', '--no-x11', '--sm-disable',
                                      '--wayland-display=clipbridge-native-test'], env=env, stdout=log, stderr=log)
            processes.append(shell)
            socket_path = Path(env['XDG_RUNTIME_DIR']) / 'clipbridge-native-test'
            for _ in range(150):
                if shell.poll() is not None:
                    raise RuntimeError((sandbox / 'gnome-shell.log').read_text())
                if socket_path.exists(): break
                time.sleep(.1)
            else: raise RuntimeError('Isolated GNOME Wayland compositor did not start')
            env['WAYLAND_DISPLAY'] = 'clipbridge-native-test'
            env['GDK_BACKEND'] = 'wayland'
            env['XDG_SESSION_TYPE'] = 'wayland'
        env['GNOME_KEYRING_CONTROL'] = str(sandbox / 'keyring-control')
        log = (sandbox / 'keyring.log').open('w'); logs.append(log)
        keyring = subprocess.Popen(['gnome-keyring-daemon', '--foreground', '--unlock', '--components=secrets',
                                    '--control-directory', env['GNOME_KEYRING_CONTROL']],
                                   stdin=subprocess.PIPE, stdout=log, stderr=log, env=env)
        processes.append(keyring)
        keyring.stdin.write(b'isolated-clipbridge-test-password\n')
        keyring.stdin.close()
        with socket.socket() as probe:
            probe.bind(('127.0.0.1', 0)); port = probe.getsockname()[1]
        env['CLIPBRIDGE_TEST_SERVER'] = f'http://127.0.0.1:{port}'
        env['CLIPBRIDGE_ADDR'] = f'127.0.0.1:{port}'
        env['CLIPBRIDGE_DB'] = str(sandbox / 'database.json')
        log = (sandbox / 'server.log').open('w'); logs.append(log)
        server = subprocess.Popen([str(ROOT / 'dist/clipbridge-server-linux-x64')], env=env, stdout=log, stderr=log)
        processes.append(server)
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        for _ in range(50):
            try:
                with opener.open(env['CLIPBRIDGE_TEST_SERVER'] + '/healthz', timeout=1):
                    break
            except OSError:
                time.sleep(.1)
        else:
            raise RuntimeError('Test server did not start')
        flutter = shutil.which('flutter') or str(ROOT / '.tools/flutter/bin/flutter')
        subprocess.run([flutter, '--suppress-analytics', 'test', 'integration_test/linux_sync_test.dart',
                        '-d', 'linux', '--reporter', 'expanded'], cwd=ROOT / 'client', env=env, check=True, timeout=420)
        saved = (sandbox / 'database.json').read_text()
        assert '原生复制测试' not in saved and '手机手动上传' not in saved
        mode = 'GNOME Wayland companion' if env.get('CLIPBRIDGE_TEST_WAYLAND') == '1' else 'native X11 listener'
        print(f'PASS: {mode}, secure keyring, real sync, ten-entry retention, loop suppression, pause/resume, global shortcut and screenshot.')
    finally:
        for process in reversed(processes):
            process.terminate()
            try: process.wait(timeout=5)
            except subprocess.TimeoutExpired: process.kill(); process.wait()
        for log in logs: log.close()
        # Keep only isolated test diagnostics, never the temporary keyring/database.
        if env.get('CLIPBRIDGE_TEST_WAYLAND') == '1' and (sandbox / 'gnome-shell.log').exists():
            shutil.copy2(sandbox / 'gnome-shell.log', ROOT / 'dist/gnome-native-test.log')

if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == '--inside':
        inside()
    else:
        with tempfile.TemporaryDirectory(prefix='clipbridge-native-') as directory:
            sandbox = Path(directory)
            env = dict(os.environ, CLIPBRIDGE_NATIVE_TEST='1', CLIPBRIDGE_NATIVE_TEST_DIR=directory,
                       CLIPBRIDGE_PROJECT_ROOT=str(ROOT), CLIPBRIDGE_REPORT_DIR=str(ROOT / 'dist'),
                       PUB_CACHE=str(ROOT / '.cache/pub'), XDG_SESSION_TYPE='x11',
                       GDK_BACKEND='x11', XDG_CURRENT_DESKTOP='GNOME', LIBGL_ALWAYS_SOFTWARE='true',
                       GTK_A11Y='none', NO_AT_BRIDGE='1')
            if '--wayland' in sys.argv:
                env['CLIPBRIDGE_TEST_WAYLAND'] = '1'
            (ROOT / 'dist').mkdir(exist_ok=True)
            go = shutil.which('go') or str(ROOT / '.tools/go/bin/go')
            subprocess.run([go, 'build', '-o', str(ROOT / 'dist/clipbridge-server-linux-x64'), '.'],
                           cwd=ROOT / 'server', env=dict(env, GOCACHE=str(ROOT / '.cache/go-build')), check=True)
            for variable, subdir in [('XDG_DATA_HOME','data'),('XDG_CONFIG_HOME','config'),
                                     ('XDG_CACHE_HOME','cache'),('XDG_RUNTIME_DIR','runtime')]:
                path = sandbox / subdir; path.mkdir(mode=0o700)
                env[variable] = str(path)
            with (ROOT / 'dist/native-environment.log').open('w') as environment_log:
                subprocess.run(['dbus-run-session', '--', sys.executable, str(Path(__file__).resolve()), '--inside'],
                               env=env, check=True, timeout=480, stderr=environment_log)
