#!/usr/bin/env python3
"""Build-time packager. Copies only dyld closure, never needs Python at run time.
This is a research packager: final multiarchitecture/third-party notices and
Developer ID signing require release-workflow integration/audit.
"""
import argparse, pathlib, subprocess, shutil, json, re, os, hashlib
p=argparse.ArgumentParser();p.add_argument('sdk',type=pathlib.Path);p.add_argument('helper',type=pathlib.Path);p.add_argument('contents',type=pathlib.Path);a=p.parse_args()
sdk=a.sdk.resolve();helper=a.helper.resolve();contents=a.contents.resolve();lib=sdk/'lib';dst=contents/'Frameworks'/'CP-SAT';helpers=contents/'Helpers'
if dst.exists() or (helpers/helper.name).exists():raise SystemExit('destination must be a fresh package directory')
dst.mkdir(parents=True);helpers.mkdir(parents=True,exist_ok=True)
def tool(name):return subprocess.check_output(['xcrun','--find',name],text=True).strip()
otool=tool('otool');vtool=tool('vtool');install=tool('install_name_tool')
def call(*args):return subprocess.check_output(args,text=True,stderr=subprocess.STDOUT)
def deps(path):return [line.strip().split(' (',1)[0] for line in call(otool,'-L',str(path)).splitlines()[1:] if line.strip()]
def rpaths(path):
 s=call(otool,'-l',str(path));return re.findall(r'cmd LC_RPATH\s+cmdsize \d+\s+path (.*?) \(offset \d+\)',s)
manifest={};queue=[helper];seen=set()
while queue:
 src=queue.pop();name=src.name
 if name in seen:continue
 seen.add(name)
 for d in deps(src):
  if d.startswith('/usr/lib/') or d.startswith('/System/Library/'):continue
  if not d.startswith('@rpath/'):raise SystemExit(f'unexpected load command {src}: {d}')
  leaf=d[len('@rpath/'):]
  if not re.fullmatch(r'lib(?:ortools|absl_\w+|protobuf|utf8_validity|utf8_range|re2|z)(?:\.\d+)*\.dylib',leaf):
   raise SystemExit(f'Unapproved bundled dependency: {leaf}')
  target=(helper.parent/'lib' if leaf.startswith('libortools.') else lib)/leaf
  if not target.exists():raise SystemExit(f'missing dependency {target}')
  if target.name not in seen:queue.append(target)
 output=helpers/name if src==helper else dst/name
 shutil.copy2(src,output,follow_symlinks=True)
 output.chmod(0o755)
 build=call(vtool,'-show-build',str(output));m=re.search(r'\bminos (\d+\.\d+(?:\.\d+)?)',build)
 if not m:raise SystemExit(f'cannot establish deployment target for {name}')
 target=tuple(map(int,m.group(1).split('.')))
 if target>(14,0,0):raise SystemExit(f'dependency {name} requires {m.group(1)} > macOS14')
 for rp in rpaths(output):
  if rp.startswith('/'):call(install,'-delete_rpath',rp,str(output))
 required='@loader_path/../Frameworks/CP-SAT' if src==helper else '@loader_path'
 if required not in rpaths(output):call(install,'-add_rpath',required,str(output))
 manifest[name]={'bytes':output.stat().st_size,'minos':m.group(1),'source':src.name}
# Sign all nested library units and helper after Mach-O rpath rewrites.
for target in sorted(dst.glob('*.dylib'))+[helpers/helper.name]:
 call('/usr/bin/codesign','--force','--sign','-','--timestamp=none',str(target))
resources=contents/'Resources'/'CP-SAT-Licenses';resources.mkdir(parents=True,exist_ok=True)
for source,folder in [(sdk/'share'/'licenses','vendor'),(sdk/'share'/'doc'/'ortools','ortools')]:
 if source.exists():shutil.copytree(source,resources/folder)
for name,item in manifest.items():
 f=helpers/name if name==helper.name else dst/name;item['sha256']=hashlib.sha256(f.read_bytes()).hexdigest();item['bytes']=f.stat().st_size
(resources/'manifest.json').write_text(json.dumps(manifest,indent=2,sort_keys=True))
print(json.dumps({'files':len(manifest),'total_bytes':sum(x['bytes'] for x in manifest.values()),'max_target':max((x['minos'] for x in manifest.values()),key=lambda q:tuple(map(int,q.split('.')))),'helper':str(helpers/helper.name)}))
