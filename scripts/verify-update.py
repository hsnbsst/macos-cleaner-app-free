#!/usr/bin/env python3
"""Verify the release archive using only the embedded public key, then reject tampering."""
from pathlib import Path
import base64
import plistlib
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile

root = Path(__file__).resolve().parent.parent
archive = root / 'Dist/YerAc-macOS.zip'
feed = root / 'Dist/appcast.xml'
ns = {'s': 'http://www.andymatuschak.org/xml-namespaces/sparkle'}
item = ET.parse(feed).find('channel/item')
assert item is not None
entry = item.find('enclosure')
assert entry is not None
signature = entry.attrib['{' + ns['s'] + '}edSignature']
with zipfile.ZipFile(archive) as z:
    main_info = next(n for n in z.namelist() if n.endswith('/Contents/Info.plist') and n.count('/') == 2)
    info = plistlib.loads(z.read(main_info))
    assert not any(n.endswith('ed25519.key') or '.update-signing/' in n for n in z.namelist())
assert item.findtext('s:version', namespaces=ns) == info['CFBundleVersion']
assert item.findtext('s:shortVersionString', namespaces=ns) == info['CFBundleShortVersionString']
assert int(entry.attrib['length']) == archive.stat().st_size
assert entry.attrib['url'] == 'https://github.com/kustasoft/macos-cleaner-app-free/releases/download/v' + info['CFBundleShortVersionString'] + '/YerAc-macOS.zip'
assert len(base64.b64decode(info['SUPublicEDKey'])) == 32
command = ['swift', '-module-cache-path', str(root / '.build/ModuleCache'), str(root / 'scripts/VerifyUpdateSignature.swift'), info['SUPublicEDKey']]
subprocess.run(command + [str(archive), signature], check=True)
with tempfile.TemporaryDirectory(prefix='YerAc-update-verify-') as temp:
    damaged = Path(temp) / 'damaged.zip'
    content = bytearray(archive.read_bytes())
    content[len(content) // 2] ^= 1
    damaged.write_bytes(content)
    rejected = subprocess.run(command + [str(damaged), signature], capture_output=True, text=True)
    assert rejected.returncode == 1, 'Tampered update was not rejected'
print('Feed version, immutable URL, archive size/signature and tamper rejection verified.')
