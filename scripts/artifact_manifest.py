#!/usr/bin/env python3
"""Bind bit/LTX artifacts to the tested RTL, constraints and build script."""
import hashlib,json,pathlib,subprocess,sys
r=pathlib.Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def inputs():
    paths=sorted((r/'rtl').glob('*.sv'))+sorted((r/'constraints').glob('*.xdc'))+[r/'scripts/build.tcl']
    return {str(p.relative_to(r)):sha(p) for p in paths}
subprocess.run([sys.executable,str(r/'scripts/check_simulation.py')],check=True)
a=r/'artifacts';manifest=a/'manifest.json'
captured=r/'build/build_inputs.json'
if '--capture' in sys.argv:
    captured.parent.mkdir(parents=True,exist_ok=True)
    captured.write_text(json.dumps(inputs(),indent=2)+'\n')
    print('Captured build input hashes.')
elif '--create' in sys.argv:
    if not (a/'build_pass.txt').exists():raise SystemExit('No timing/DRC-verified build')
    if not captured.exists() or json.loads(captured.read_text())!=inputs():
        raise SystemExit('Inputs changed during build: rebuild before programming')
    tested=json.loads((r/'build/simulation_pass.json').read_text())
    (a/'simulation_pass.json').write_text(json.dumps(tested,indent=2)+'\n')
    data={'inputs':inputs(),'simulation':tested['sha256'],
          'artifacts':{n:sha(a/n) for n in ['elevator_top.bit','elevator_top.ltx']}}
    manifest.write_text(json.dumps(data,indent=2)+'\n')
else:
    data=json.loads(manifest.read_text())
    if data['inputs']!=inputs():raise SystemExit('RTL/constraints/build changed: rebuild before programming')
    if data['simulation']!=json.loads((r/'build/simulation_pass.json').read_text())['sha256']:
        raise SystemExit('Artifact verification is stale: rerun build')
    for n,h in data['artifacts'].items():
        if sha(a/n)!=h:raise SystemExit('Artifact changed: '+n)
    print('Verified bit/LTX pair matches tested sources and constraints.')
