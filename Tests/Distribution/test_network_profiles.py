import contextlib,datetime,io,os,plistlib,runpy,tempfile,unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
SCRIPT=Path(__file__).resolve().parents[2]/'scripts/network-profiles.py'
class NetworkProfileTests(unittest.TestCase):
    def check(self,wrong_id=False,missing_group=False):
        team='ABCDE12345'
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory);env={'YERAC_EXPECTED_TEAM_ID':team}
            profiles={}
            for kind,identifier in [('APP','com.kustasoft.yerac'),('FILTER','com.kustasoft.yerac.network-filter')]:
                profile=str(root/(kind+'.profile'));entitlement=root/(kind+'.entitlements')
                env['YERAC_'+kind+'_PROFILE']=profile;env['YERAC_'+kind+'_ENTITLEMENTS']=str(entitlement)
                entitlement.write_bytes(plistlib.dumps({'com.apple.developer.networking.networkextension':['content-filter-provider-systemextension']}))
                ent={'com.apple.application-identifier':team+'.'+identifier,'com.apple.developer.networking.networkextension':['content-filter-provider-systemextension'],'com.apple.security.application-groups':[team+'.*']}
                if kind=='APP':ent['com.apple.developer.system-extension.install']=True
                if wrong_id and kind=='APP':ent['com.apple.application-identifier']=team+'.com.kustasoft.yerac.network-filter'
                if missing_group:ent.pop('com.apple.security.application-groups')
                profiles[profile]=plistlib.dumps({'Entitlements':ent,'ProvisionsAllDevices':True,'ExpirationDate':datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)+datetime.timedelta(days=2)})
            with patch.dict(os.environ,env),patch('subprocess.run',side_effect=lambda args,**kwargs:SimpleNamespace(stdout=profiles[args[-1]])),contextlib.redirect_stdout(io.StringIO()):
                runpy.run_path(str(SCRIPT),run_name='__main__')
            app=plistlib.loads((root/'APP.entitlements').read_bytes());self.assertEqual(app['com.apple.security.application-groups'],[team+'.com.kustasoft.yerac'])
            self.assertEqual(app['com.apple.application-identifier'],team+'.com.kustasoft.yerac')
    def test_expected_profiles_generate_team_scoped_ipc_group(self):self.check()
    def test_prefix_matching_extension_profile_cannot_sign_host(self):
        with self.assertRaises(SystemExit):self.check(wrong_id=True)
    def test_unprovisioned_ipc_group_stops_build(self):
        with self.assertRaises(SystemExit):self.check(missing_group=True)
