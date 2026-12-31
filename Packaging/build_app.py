#!/usr/bin/env python3
"""Build a Release app into a new destination; never replace an existing app."""
from pathlib import Path
import argparse,datetime,json,plistlib,shutil,subprocess,platform,sys
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--output',type=Path,help='New .app path; default: timestamped path in dist/')
p.add_argument('--arch',choices=('arm64','x86_64'),default=platform.machine(),help='Target architecture, default host architecture')
p.add_argument('--cpsat-cache',type=Path,default=ROOT/'.build'/'cpsat-sdk',help='Pinned OR-Tools SDK/build cache, never committed to Git')
a=p.parse_args();dest=(a.output or ROOT/'dist'/('qETRC-'+datetime.datetime.now().strftime('%Y%m%d-%H%M%S')+'.app')).resolve()
if dest.suffix!='.app' or dest.exists():p.error('Choose a new .app destination; existing applications are never overwritten')
build=['swift','build','--package-path',str(ROOT),'-c','release','--arch',a.arch]
subprocess.run(build,check=True)
bin_dir=Path(subprocess.check_output(build+['--show-bin-path'],text=True).strip());binary=bin_dir/'QETRCMac'
if not binary.is_file():raise SystemExit('Release executable missing')
contents=dest/'Contents';(contents/'MacOS').mkdir(parents=True,exist_ok=False);(contents/'Resources').mkdir()
shutil.copy2(binary,contents/'MacOS/QETRCMac')
plist=plistlib.loads((ROOT/'Packaging/Info.plist').read_bytes());plist['CFBundleIconFile']='qETRC'
(contents/'Info.plist').write_bytes(plistlib.dumps(plist,sort_keys=False))
shutil.copy2(ROOT/'Packaging/Assets/qETRC.icns',contents/'Resources/qETRC.icns')
license_file=ROOT/'LICENSE'
if license_file.is_file():shutil.copy2(license_file,contents/'Resources/COPYING')
# Build a matching native CP-SAT solver and embedded dynamic-library closure.
# There is no end-user Python/SDK installation; fail rather than produce a
# silently incomplete app with no automatic scheduling backend.
subprocess.run([sys.executable,str(ROOT/'Packaging'/'CPSAT'/'build-helper.py'),'--arch',a.arch,'--cache',str(a.cpsat_cache),'--contents',str(contents)],check=True)
subprocess.run(['codesign','--sign','-','--options','runtime','--timestamp=none',str(dest)],check=True)
subprocess.run(['codesign','--verify','--deep','--strict',str(dest)],check=True)
print(json.dumps({'application':str(dest),'configuration':'release','architecture':a.arch+'; not Universal','cpsat':'OR-Tools v9.15 native helper embedded','signing':'ad-hoc; not notarized'},ensure_ascii=False,indent=2))
