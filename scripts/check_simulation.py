#!/usr/bin/env python3
import hashlib,json,pathlib
r=pathlib.Path(__file__).resolve().parents[1]
s=sorted((r/'rtl').glob('*.sv'))+sorted((r/'tb').glob('*.sv'))
h=hashlib.sha256(b''.join(str(p.relative_to(r)).encode()+p.read_bytes() for p in s)).hexdigest()
p=r/'build/simulation_pass.json'
if not p.exists() or json.loads(p.read_text()).get('sha256')!=h:
    raise SystemExit('Run scripts/run_sim.py: simulation is missing or sources changed.')
print('Simulation digest matches current RTL and testbenches.')
