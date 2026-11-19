#!/usr/bin/env python3
"""Build a Release app into a new destination; never replace an existing app."""
from pathlib import Path
import argparse,datetime,json,plistlib,shutil,subprocess
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--output',type=Path,help='New .app path; default: timestamped path in dist/')
a=p.parse_args();dest=(a.output or ROOT/'dist'/('qETRC-'+datetime.datetime.now().strftime('%Y%m%d-%H%M%S')+'.app')).resolve()
if dest.suffix!='.app' or dest.exists():p.error('Choose a new .app destination; existing applications are never overwritten')
subprocess.run(['swift','build','--package-path',str(ROOT),'-c','release'],check=True)
bin_dir=Path(subprocess.check_output(['swift','build','--package-path',str(ROOT),'-c','release','--show-bin-path'],text=True).strip());binary=bin_dir/'QETRCMac'
if not binary.is_file():raise SystemExit('Release executable missing')
contents=dest/'Contents';(contents/'MacOS').mkdir(parents=True,exist_ok=False);(contents/'Resources').mkdir()
shutil.copy2(binary,contents/'MacOS/QETRCMac')
plist=plistlib.loads((ROOT/'Packaging/Info.plist').read_bytes());plist['CFBundleIconFile']='qETRC'
(contents/'Info.plist').write_bytes(plistlib.dumps(plist,sort_keys=False))
shutil.copy2(ROOT/'Packaging/Assets/qETRC.icns',contents/'Resources/qETRC.icns')
license_file=ROOT/'LICENSE'
if license_file.is_file():shutil.copy2(license_file,contents/'Resources/COPYING')
subprocess.run(['codesign','--sign','-','--options','runtime','--timestamp=none',str(dest)],check=True)
subprocess.run(['codesign','--verify','--deep','--strict',str(dest)],check=True)
print(json.dumps({'application':str(dest),'configuration':'release','architecture':'host native; not Universal','signing':'ad-hoc; not notarized'},ensure_ascii=False,indent=2))
