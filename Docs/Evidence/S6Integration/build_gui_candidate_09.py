#!/usr/bin/env python3
"""Build a real isolated app; retain its exact production source identity."""
import hashlib,json,pathlib,plistlib,shutil,subprocess,tempfile,datetime
r=pathlib.Path(__file__).resolve().parents[3]
d=r/'Docs/Evidence/S6Integration/GUI/build-candidate-09'
d.mkdir(parents=True,exist_ok=False)
def sources():
    return {str(p.relative_to(r)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted((r/'Sources').rglob('*.swift'))}
before=sources()
with (d/'build.log').open('xb') as f:subprocess.run(['swift','build'],cwd=r,stdout=f,stderr=subprocess.STDOUT,check=True)
binarydir=pathlib.Path(subprocess.check_output(['swift','build','--show-bin-path'],cwd=r,text=True).strip())
t=pathlib.Path(tempfile.mkdtemp(prefix='qetrc-s6-gui-',dir='/private/tmp'))
app=t/'QETRCS6Integration.app';c=app/'Contents';(c/'MacOS').mkdir(parents=True)
exe=c/'MacOS/QETRCS6Integration';shutil.copy2(binarydir/'QETRCMac',exe)
with (c/'Info.plist').open('xb') as f:plistlib.dump({'CFBundleExecutable':'QETRCS6Integration','CFBundleIdentifier':'org.qetrc.s6integration','CFBundleName':'QETRCS6Integration','CFBundlePackageType':'APPL','CFBundleVersion':'20261115','CFBundleShortVersionString':'S6-candidate-09','NSHighResolutionCapable':True,'LSMinimumSystemVersion':'14.0','CFBundleDocumentTypes':[{'CFBundleTypeName':'qETRC Diagram','CFBundleTypeRole':'Editor','LSHandlerRank':'Alternate','LSItemContentTypes':['org.qetrc.pyetgr']}],'UTImportedTypeDeclarations':[{'UTTypeIdentifier':'org.qetrc.pyetgr','UTTypeConformsTo':['public.json'],'UTTypeTagSpecification':{'public.filename-extension':['pyetgr']}}]},f)
with (d/'codesign.log').open('xb') as f:subprocess.run(['codesign','--force','--sign','-',str(app)],stdout=f,stderr=subprocess.STDOUT,check=True)
testfile=t/'S6-Renderer-Validation.pyetgr';shutil.copy2(r/'Docs/Evidence/S6Integration/GUI/round07-modifier-saved.pyetgr',testfile)
assert sources()==before,'Production changed during build'
identity={'time':datetime.datetime.now().astimezone().isoformat(),'application':str(app),'executable':str(exe),'binary_sha256':hashlib.sha256(exe.read_bytes()).hexdigest(),'sources':before,'test_file':str(testfile),'input_sha256':hashlib.sha256(testfile.read_bytes()).hexdigest()}
(d/'identity.json').write_text(json.dumps(identity,ensure_ascii=False,indent=2))
print(json.dumps({k:v for k,v in identity.items() if k!='sources'},ensure_ascii=False,indent=2))
