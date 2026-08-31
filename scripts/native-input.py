#!/usr/bin/env python3
"""Send the test hotkey only inside the isolated native test display."""
import ctypes as C
import os
import re
import subprocess
import sys

if os.environ.get('CLIPBRIDGE_NATIVE_TEST') != '1':
    raise SystemExit('Refusing keyboard injection outside the isolated test environment')
x11 = C.CDLL('libX11.so.6')
xtst = C.CDLL('libXtst.so.6')
x11.XOpenDisplay.argtypes = [C.c_char_p]
x11.XOpenDisplay.restype = C.c_void_p
x11.XStringToKeysym.argtypes = [C.c_char_p]
x11.XStringToKeysym.restype = C.c_ulong
x11.XKeysymToKeycode.argtypes = [C.c_void_p, C.c_ulong]
x11.XKeysymToKeycode.restype = C.c_uint
x11.XFlush.argtypes = [C.c_void_p]
x11.XCloseDisplay.argtypes = [C.c_void_p]
xtst.XTestFakeKeyEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
display = x11.XOpenDisplay(None)
if not display:
    raise SystemExit('Cannot open isolated display')
try:
    if os.environ.get('CLIPBRIDGE_TEST_WAYLAND') == '1':
        # Focus only a child window on the private outer Xvfb display. Keyboard
        # events then flow through the nested compositor's real keybinding path.
        tree = subprocess.check_output(['xwininfo', '-root', '-tree'], text=True)
        candidates = []
        for line in tree.splitlines():
            match = re.search(r'^\s*(0x[0-9a-fA-F]+).*?\s(\d+)x(\d+)[+-]', line)
            if match and 'Root window' not in line:
                width, height = int(match[2]), int(match[3])
                if width > 300 and height > 300:
                    candidates.append((width * height, int(match[1], 16)))
        if not candidates:
            raise SystemExit('Nested compositor window not found')
        x11.XSetInputFocus.argtypes = [C.c_void_p, C.c_ulong, C.c_int, C.c_ulong]
        window = max(candidates)[1]
        x11.XSetInputFocus(display, window, 2, 0)
        if '--prime' in sys.argv:
            import time
            escape = x11.XKeysymToKeycode(display, x11.XStringToKeysym(b'Escape'))
            xtst.XTestFakeKeyEvent(display, escape, 1, 0)
            xtst.XTestFakeKeyEvent(display, escape, 0, 0)
            x11.XFlush(display)
            time.sleep(.2)
            x11.XWarpPointer.argtypes = [C.c_void_p, C.c_ulong, C.c_ulong, C.c_int, C.c_int,
                                        C.c_uint, C.c_uint, C.c_int, C.c_int]
            x11.XWarpPointer(display, 0, window, 0, 0, 0, 0, 500, 100)
            xtst.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
            xtst.XTestFakeButtonEvent(display, 1, 1, 0)
            xtst.XTestFakeButtonEvent(display, 1, 0, 0)
            x11.XFlush(display)
            raise SystemExit(0)
    keys = [x11.XKeysymToKeycode(display, x11.XStringToKeysym(k)) for k in [b'Control_L', b'Alt_L', b'v']]
    for key in keys:
        xtst.XTestFakeKeyEvent(display, key, 1, 0)
    for key in reversed(keys):
        xtst.XTestFakeKeyEvent(display, key, 0, 0)
    x11.XFlush(display)
finally:
    x11.XCloseDisplay(display)
