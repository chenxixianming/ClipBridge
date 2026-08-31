#!/usr/bin/env python3
from pathlib import Path
import subprocess
import zipfile

root = Path(__file__).resolve().parents[1]
source = root / 'platform/gnome/clipbridge@local'
subprocess.run(['glib-compile-schemas', '--strict', str(source / 'schemas')], check=True)
output = root / 'dist/clipbridge@local.shell-extension.zip'
output.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(output, 'w', zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(source.rglob('*')):
        if path.is_file():
            archive.write(path, path.relative_to(source))
print(output)
