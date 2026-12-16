"""The packaged and local bridge entry points must both resolve without feature plugins."""
import importlib.util
import json
from pathlib import Path
import re
import sys
import unittest

sys.dont_write_bytecode = True
RUNTIME = Path(__file__).resolve().parents[1]
BRIDGE = RUNTIME / 'bridge/dsh-go-bridge'
spec = importlib.util.spec_from_file_location('rtbuild', RUNTIME / 'lib/rtbuild.py')
rtbuild = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rtbuild)


class BridgeDependencyTests(unittest.TestCase):
    def test_local_overlay_loads_only_the_packaged_bridge_by_path(self):
        entries = rtbuild.overlay_entries({}, with_pnpm=True, with_bridge=True)
        patch = entries[rtbuild.DSH_WEB_PATCH.lstrip('/')].data.decode()
        self.assertEqual(re.findall(r'^    - id: (.+)$', patch, re.M), ['dsh-go-bridge'])
        self.assertIn('name: ' + rtbuild.DSH_GO_BRIDGE + '/lib/index.js', patch)
        self.assertIn('appExecHosts: true', patch)
        self.assertIn('fallbackRegistries:', patch)

    def test_remote_bundle_loads_its_published_entry_point(self):
        manifest = json.loads((BRIDGE / 'package.json').read_text())
        patch = (BRIDGE / manifest['dsh']['bundle']['patch']).read_text()
        self.assertEqual(re.findall(r'^\s+name: (.+)$', patch, re.M), [manifest['name']])
        for entry in manifest['exports'].values():
            self.assertTrue((BRIDGE / entry).is_file(), entry)


if __name__ == '__main__':
    unittest.main(verbosity=2)
