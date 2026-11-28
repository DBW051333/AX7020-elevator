#!/usr/bin/env python3
"""Run self-checking XSim benches and record a digest only after all pass."""
import hashlib,json,os,pathlib,subprocess,sys
ROOT=pathlib.Path(__file__).resolve().parents[1]
BIN=pathlib.Path(os.environ.get('VIVADO_BIN','/vivado/2025.2/Vivado/bin'))
BUILD=ROOT/'build/sim';BUILD.mkdir(parents=True,exist_ok=True)
def files():
    return sorted((ROOT/'rtl').glob('*.sv'))+sorted((ROOT/'tb').glob('*.sv'))
sources=files()
digest=lambda:hashlib.sha256(b''.join(str(p.relative_to(ROOT)).encode()+p.read_bytes() for p in files())).hexdigest()
starting_digest=digest()
marker=ROOT/'build/simulation_pass.json';marker.unlink(missing_ok=True)
benches=['tb_system','tb_enroute','tb_inputs','tb_scan_display','tb_top','tb_timing']
def run(args,log):
    with log.open('w') as out:
        p=subprocess.run([str(x) for x in args],cwd=BUILD,stdout=out,stderr=subprocess.STDOUT)
    text=log.read_text(errors='replace')
    if p.returncode:
        print(text[-12000:]);raise SystemExit(p.returncode)
    return text
run([BIN/'xvlog','--sv',*sources],BUILD/'compile.log')
results={}
for bench in benches:
    run([BIN/'xelab',bench,'-s',bench,'--debug','typical','-mt','2'],BUILD/f'{bench}_elaborate.log')
    log=run([BIN/'xsim',bench,'-runall'],BUILD/f'{bench}.log')
    lines=[line for line in log.splitlines() if 'PASS ' in line]
    if not any(f'PASS {bench}' in line for line in lines) or 'Fatal:' in log or 'Error:' in log:
        print(log[-12000:]);raise SystemExit(f'{bench} did not pass')
    results[bench]=lines
    print('\n'.join(lines),flush=True)
if digest()!=starting_digest:
    raise SystemExit('Sources changed during simulation; run again before building.')
marker.write_text(json.dumps({'sha256':starting_digest,'benches':results},indent=2)+'\n')
print('ALL SIMULATIONS PASSED',flush=True)
