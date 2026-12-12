#!/usr/bin/env python3
"""Developer ID/notary preflight and resumable submissions. Never print credentials."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parent.parent

def run(args, timeout=90):
    result = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if result.returncode:
        # notarytool receives only key file paths/IDs, never secret contents or passwords.
        raise RuntimeError((result.stderr or result.stdout or 'Command failed')[:4000])
    return result.stdout

def authentication():
    profile = os.environ.get('YERAC_NOTARY_PROFILE')
    if profile:
        return ['--keychain-profile', profile]
    required = ['ASC_KEY_PATH', 'ASC_KEY_ID']
    if not all(os.environ.get(k) for k in required):
        raise RuntimeError('Configure ASC_KEY_PATH/ASC_KEY_ID (and ASC_ISSUER_ID for team keys), or YERAC_NOTARY_PROFILE in .local/signing.env')
    key = Path(os.environ['ASC_KEY_PATH']).expanduser()
    if not key.is_file():
        raise RuntimeError('The configured Apple API key file is missing')
    args = ['--key', str(key), '--key-id', os.environ['ASC_KEY_ID']]
    if os.environ.get('ASC_ISSUER_ID'):
        args += ['--issuer', os.environ['ASC_ISSUER_ID']]
    return args

def identity():
    configured = os.environ.get('YERAC_SIGN_IDENTITY', '')
    team = os.environ.get('YERAC_EXPECTED_TEAM_ID', '')
    if not configured or configured == '-' or not re.fullmatch(r'[A-Z0-9]{10}', team):
        raise RuntimeError('Set YERAC_SIGN_IDENTITY and YERAC_EXPECTED_TEAM_ID; ad-hoc signing is not accepted here')
    identities = run(['/usr/bin/security', 'find-identity', '-v', '-p', 'codesigning'])
    matches = [line for line in identities.splitlines() if configured in line and 'Developer ID Application:' in line and '(' + team + ')' in line]
    if len(matches) != 1:
        raise RuntimeError('A unique valid Developer ID Application identity for the expected team is required')
    return team

def validate_app():
    app = ROOT / 'Dist/Yer Aç.app'
    team = identity()
    run(['/usr/bin/codesign', '--verify', '--deep', '--strict', str(app)])
    details = subprocess.run(['/usr/bin/codesign', '-d', '--verbose=4', str(app)], capture_output=True, text=True, check=True).stderr
    if 'Identifier=com.kustasoft.yerac\n' not in details or 'Authority=Developer ID Application:' not in details or 'TeamIdentifier=' + team not in details or 'runtime' not in details or 'Timestamp=' not in details:
        raise RuntimeError('App must have a timestamped Developer ID signature, Hardened Runtime and expected team')
    run(['/usr/bin/lipo', str(app / 'Contents/MacOS/YerAc'), '-verify_arch', 'x86_64', 'arm64'])
    helper = app / 'Contents/Helpers/YerAcFanHelper'
    helper_details = subprocess.run(['/usr/bin/codesign', '-d', '--verbose=4', str(helper)], capture_output=True, text=True, check=True).stderr
    if not all(value in helper_details for value in ('Identifier=com.kustasoft.yerac.fan-helper', 'Authority=Developer ID Application:', 'TeamIdentifier=' + team, 'runtime', 'Timestamp=')):
        raise RuntimeError('Fan helper must share the Developer ID team, use its fixed identifier and Hardened Runtime')
    run(['/usr/bin/lipo', str(helper), '-verify_arch', 'x86_64', 'arm64'])
    extension = app / 'Contents/Library/SystemExtensions/com.kustasoft.yerac.network-filter.systemextension'
    extension_details = subprocess.run(['/usr/bin/codesign', '-d', '--verbose=4', str(extension)], capture_output=True, text=True, check=True).stderr
    if not all(v in extension_details for v in ('Identifier=com.kustasoft.yerac.network-filter', 'Authority=Developer ID Application:', 'TeamIdentifier=' + team, 'runtime', 'Timestamp=')):
        raise RuntimeError('Network filter must have the expected Developer ID signature and Hardened Runtime')
    run(['/usr/bin/lipo', str(extension / 'Contents/MacOS/YerAcNetworkFilter'), '-verify_arch', 'x86_64', 'arm64'])
    import plistlib
    for bundle in (app, extension):
        ent = subprocess.run(['/usr/bin/codesign', '-d', '--entitlements', ':-', str(bundle)], capture_output=True, check=True)
        values = plistlib.loads(ent.stdout)
        if values.get('com.apple.developer.networking.networkextension') != ['content-filter-provider-systemextension']:
            raise RuntimeError('Missing or overly broad network filter entitlement')
        if values.get('com.apple.security.application-groups') != [team + '.com.kustasoft.yerac']:
            raise RuntimeError('Missing or overly broad IPC app group entitlement')
        bundle_info = plistlib.loads((bundle / 'Contents/Info.plist').read_bytes())
        if not bundle_info.get('NSSystemExtensionUsageDescription'):
            raise RuntimeError('Missing system extension usage explanation')
        if bundle == extension and bundle_info.get('NetworkExtension', {}).get('NEMachServiceName') != team + '.com.kustasoft.yerac.network-filter':
            raise RuntimeError('Network Mach service does not match the app group/signing team')
        if not (bundle / 'Contents/embedded.provisionprofile').is_file():
            raise RuntimeError('Missing network provisioning profile')
    return app

def notarize(path, label, max_seconds=1200):
    path = path.resolve()
    if not path.is_relative_to((ROOT / 'Dist').resolve()) or not path.is_file() or path.suffix not in {'.zip', '.dmg'}:
        raise RuntimeError('Only this project\'s generated Dist ZIP/DMG files can be submitted')
    validate_app()
    auth = authentication()
    directory = ROOT / 'Dist/notarization'; directory.mkdir(parents=True, exist_ok=True)
    receipt = directory / (label + '.json')
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    state = json.loads(receipt.read_text()) if receipt.exists() else {}
    if state.get('sha256') != digest or not state.get('id'):
        response = json.loads(run(['/usr/bin/xcrun', 'notarytool', 'submit', str(path), *auth, '--output-format', 'json'], timeout=180))
        state = {'id': response['id'], 'sha256': digest, 'artifact': path.name, 'status': 'Submitted'}
        receipt.write_text(json.dumps(state, indent=2))
        print('Submitted ' + label + ': ' + state['id'], flush=True)
    submission = state['id']
    if not re.fullmatch(r'[0-9a-fA-F-]{36}', submission):
        raise RuntimeError('Invalid submission receipt')
    deadline = time.monotonic() + max_seconds
    previous = None
    while time.monotonic() < deadline:
        response = json.loads(run(['/usr/bin/xcrun', 'notarytool', 'info', submission, *auth, '--output-format', 'json']))
        status = response.get('status', '')
        state['status'] = status; receipt.write_text(json.dumps(state, indent=2))
        if status != previous:
            print('Notarization ' + label + ': ' + status, flush=True); previous = status
        if status in {'Accepted', 'Invalid', 'Rejected'}:
            log_path = directory / (label + '-log.json')
            run(['/usr/bin/xcrun', 'notarytool', 'log', submission, *auth, str(log_path)])
            if status != 'Accepted':
                raise RuntimeError('Notarization rejected; inspect ' + str(log_path))
            log = json.loads(log_path.read_text())
            if any(issue.get('severity') == 'error' for issue in (log.get('issues') or [])):
                raise RuntimeError('Notarization log contains errors')
            print('Accepted; notary log warnings: ' + str(len(log.get('issues') or [])), flush=True)
            return
        time.sleep(20)
    raise RuntimeError('Apple is still processing. Receipt saved; rerun the notarize lane to resume without republishing or bypassing checks')

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['check', 'notarize'])
    parser.add_argument('artifact', nargs='?')
    parser.add_argument('--label', choices=['app', 'dmg'], default='app')
    parser.add_argument('--identity-only', action='store_true')
    args = parser.parse_args()
    if args.action == 'check':
        identity(); print('Valid Developer ID Application identity found')
        if not args.identity_only:
            data = json.loads(run(['/usr/bin/xcrun', 'notarytool', 'history', *authentication(), '--output-format', 'json']))
            print('Notary API authentication verified (read only)')
    else:
        if not args.artifact: parser.error('Artifact is required')
        notarize(Path(args.artifact), args.label)

if __name__ == '__main__':
    try: main()
    except (RuntimeError, subprocess.SubprocessError, OSError, ValueError, KeyError) as error:
        print('Distribution stopped: ' + str(error), file=sys.stderr); sys.exit(1)
