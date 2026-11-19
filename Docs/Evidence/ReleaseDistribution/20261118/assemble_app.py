from pathlib import Path
import json,hashlib,subprocess,plistlib,shutil,datetime
r=Path(__file__).resolve().parents[4];e=Path(__file__).resolve().parent;s=Path(json.loads((e/'build-location.json').read_text())['scratch']);delivery=r/'dist/qETRC-Release-20261118';delivery.mkdir(exist_ok=False)
stage=s/'dmg-stage';stage.mkdir();app=stage/'qETRC.app';contents=app/'Contents';(contents/'MacOS').mkdir(parents=True);(contents/'Resources').mkdir()
exe=contents/'MacOS/QETRCMac';arms=[s/a/'out/Products/Release/QETRCMac' for a in ['arm64','x86_64']]
cmd=['lipo','-create',*[str(x) for x in arms],'-output',str(exe)];subprocess.run(cmd,check=True)
plist=plistlib.loads((r/'Packaging/Info.plist').read_bytes());plist['CFBundleVersion']='2026111801';plist['CFBundleIconFile']='qETRC';plist['CFBundleIconName']='qETRC';plist['NSHumanReadableCopyright']='qETRC contributors; native SwiftUI test distribution. See accompanying source and license notices.'
with (contents/'Info.plist').open('xb') as f:plistlib.dump(plist,f)
shutil.copy2(r/'Packaging/ReleaseAssets/qETRC-20261118.icns',contents/'Resources/qETRC.icns');shutil.copy2(r/'upstream/LICENSE',contents/'Resources/COPYING-upstream-GPL3.txt')
cmd=['codesign','--sign','-','--options','runtime','--timestamp=none',str(app)]
with (e/'app-sign.log').open('xb') as f:subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,check=True)
checks={}
for name,args in {'signature-verify':['codesign','--verify','--deep','--strict','--verbose=2',str(app)],'signature-details':['codesign','-dvvv',str(app)],'architecture':['lipo','-info',str(exe)],'dependencies':['otool','-L',str(exe)],'minimum-os':['otool','-l',str(exe)],'gatekeeper':['spctl','--assess','--type','execute','--verbose=4',str(app)]}.items():
 p=subprocess.run(args,capture_output=True,text=True);checks[name]={'argv':args,'exit_code':p.returncode}
 with (e/(name+'.log')).open('x') as f:f.write(p.stdout+p.stderr)
 if name not in ['gatekeeper']:assert p.returncode==0
h=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
identity={'built':datetime.datetime.now().astimezone().isoformat(),'delivery':str(delivery),'stage':str(stage),'application':str(app),'executable':str(exe),'binary_sha256':h(exe),'bundle':plist,'architecture_slices':{a:h(p) for a,p in zip(['arm64','x86_64'],arms)},'logo':str(r/'Packaging/ReleaseAssets/qETRC-logo-v4-20261118.png'),'logo_sha256':h(r/'Packaging/ReleaseAssets/qETRC-logo-v4-20261118.png'),'checks':checks,'signing':'ad-hoc hardened runtime; no Developer ID identity, no notarization or staple claim','intel_runtime_tested':False}
with (e/'app-identity.json').open('x') as f:json.dump(identity,f,ensure_ascii=False,indent=2)
print(json.dumps({k:v for k,v in identity.items() if k not in ['bundle','checks']},ensure_ascii=False,indent=2))
