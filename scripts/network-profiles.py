#!/usr/bin/env python3
"""Validate Developer ID network profiles and produce narrowly scoped entitlements."""
import datetime,os,plistlib,subprocess
from pathlib import Path
team=os.environ['YERAC_EXPECTED_TEAM_ID']
for prefix,identifier in [('APP','com.kustasoft.yerac'),('FILTER','com.kustasoft.yerac.network-filter')]:
    data=subprocess.run(['/usr/bin/security','cms','-D','-i',os.environ['YERAC_'+prefix+'_PROFILE']],check=True,capture_output=True).stdout
    profile=plistlib.loads(data);ent=profile['Entitlements']
    if profile['ExpirationDate']<=datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None) or not profile.get('ProvisionsAllDevices') or ent.get('com.apple.application-identifier')!=team+'.'+identifier or 'content-filter-provider-systemextension' not in ent.get('com.apple.developer.networking.networkextension',[]):
        raise SystemExit('Invalid/expired Developer ID network profile: '+identifier)
    if prefix=='APP' and not ent.get('com.apple.developer.system-extension.install'):raise SystemExit('System extension install capability required')
    path=Path(os.environ['YERAC_'+prefix+'_ENTITLEMENTS']);values=plistlib.loads(path.read_bytes())
    values['com.apple.application-identifier']=team+'.'+identifier;values['com.apple.developer.team-identifier']=team
    group=team+'.com.kustasoft.yerac'
    allowed=ent.get('com.apple.security.application-groups',[])
    if group not in allowed and team+'.*' not in allowed:raise SystemExit('App Groups capability missing from network profile')
    values['com.apple.security.application-groups']=[group]
    path.write_bytes(plistlib.dumps(values))
print('Developer ID network profiles validated')
