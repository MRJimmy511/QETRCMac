#!/usr/bin/env python3
"""Build and package the pinned official OR-Tools C++ native helper.
No Python dependency in the produced application. Build cache is outside Git.
"""
import argparse, hashlib, pathlib, platform, subprocess, sys, tarfile, shutil, os
HERE=pathlib.Path(__file__).resolve().parent
VERSION='9.15.6755';TAG='v9.15'
ARCHES={'arm64': 'de0400a45939a66ee13cd8360c230e830fc5e03a6ed5a8a8b60f58a39e4a67bc', 'x86_64': 'd2d36482727520ccaff979eba16f53e6b2cabf40b6fd1126e4d3b34fad2fe851'}
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--arch',choices=ARCHES,default=platform.machine());p.add_argument('--cache',type=pathlib.Path,required=True);p.add_argument('--contents',type=pathlib.Path,required=True);a=p.parse_args()
cache=a.cache.resolve();cache.mkdir(parents=True,exist_ok=True);contents=a.contents.resolve()
name=f'or-tools_{a.arch}_macOS-26.2_cpp_v{VERSION}'
archive=cache/f'ortools-9.15-{a.arch}.tar.gz';sdk=cache/name
url=f'https://github.com/google/or-tools/releases/download/{TAG}/{name}.tar.gz'
def digest(path):
 h=hashlib.sha256()
 with path.open('rb') as f:
  for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
 return h.hexdigest()
if not archive.is_file():
 part=archive.with_suffix('.partial');subprocess.run(['curl','--fail','--location','--continue-at','-','--max-time','900','--output',str(part),url],check=True)
 if digest(part)!=ARCHES[a.arch]:raise SystemExit(f'SDK checksum mismatch: {part}')
 part.rename(archive)
if digest(archive)!=ARCHES[a.arch]:raise SystemExit(f'SDK checksum mismatch: {archive}')
if not sdk.is_dir():
 # Verified exact official archive, with macOS SDK symlinks; tar extraction
 # is restricted to a dedicated cache directory.
 with tarfile.open(archive,'r:gz') as tar:
  for m in tar.getmembers():
   path=pathlib.PurePosixPath(m.name)
   if path.is_absolute() or '..' in path.parts or not path.parts or path.parts[0]!=name:raise SystemExit('Unexpected archive member')
 subprocess.run(['tar','-xzf',str(archive),'-C',str(cache)],check=True)
# Verify the extracted cache, not just the downloaded archive. This catches
# stale/modified library or header bytes without deleting a user-supplied cache.
with tarfile.open(archive,'r|gz') as tar:
 for m in tar:
  path=pathlib.PurePosixPath(m.name)
  if path.is_absolute() or '..' in path.parts or not path.parts or path.parts[0]!=name:raise SystemExit('Unexpected archive member')
  dst=cache/path
  if m.issym():
   if not dst.is_symlink() or os.readlink(dst)!=m.linkname or sdk not in dst.resolve().parents:raise SystemExit(f'SDK symlink mismatch: {dst}')
  elif m.isfile():
   if not dst.is_file() or dst.is_symlink() or dst.stat().st_size!=m.size:raise SystemExit(f'SDK file mismatch: {dst}')
   h=hashlib.sha256();f=tar.extractfile(m)
   if f is None:raise SystemExit(f'Cannot verify archive member: {dst}')
   for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
   if h.hexdigest()!=digest(dst):raise SystemExit(f'SDK checksum mismatch: {dst}')
  elif m.isdir() and not dst.is_dir():raise SystemExit(f'SDK directory mismatch: {dst}')
# The SDK supplies headers and pinned dependencies only. Never link its
# prebuilt libortools (COIN-OR and a floating bzip2 source revision).
import tempfile
archive=cache/'or-tools-v9.15.tar.gz'
if not archive.exists():
 subprocess.run(['curl','-fL','--max-time','900','-o',str(archive),'https://codeload.github.com/google/or-tools/tar.gz/refs/tags/v9.15'],check=True)
if digest(archive)!='6395a00a97ff30af878ee8d7fd5ad0ab1c7844f7219182c6d71acbee1b5f3026':
 raise SystemExit('Unexpected OR-Tools source archive')
with tempfile.TemporaryDirectory(dir=cache,prefix='sat-') as tmp:
 root=pathlib.Path(tmp);build=root/'build';src=root/'or-tools-9.15'
 subprocess.run(['tar','-xzf',str(archive),'-C',str(root)],check=True)
 system=subprocess.check_output(['xcrun','--show-sdk-path'],text=True).strip()
 subprocess.run(['cmake','-S',str(src),'-B',str(build),'-DBUILD_TESTING=OFF','-DBUILD_SAMPLES=OFF',
  '-DBUILD_EXAMPLES=OFF','-DUSE_COINOR=OFF','-DUSE_SCIP=OFF','-DUSE_HIGHS=OFF','-DBUILD_DEPS=OFF','-DCMAKE_CXX_FLAGS=-DEIGEN_MPL2_ONLY',
  f'-DBZIP2_LIBRARY_RELEASE={system}/usr/lib/libbz2.tbd',f'-DBZIP2_INCLUDE_DIR={system}/usr/include',
  f'-DCMAKE_PREFIX_PATH={sdk}','-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0',f'-DCMAKE_OSX_ARCHITECTURES={a.arch}'],check=True)
 subprocess.run(['cmake','--build',str(build),'--target','ortools','--parallel','6'],check=True)
 helper=build/'qetrc-cpsat-helper'
 subprocess.run(['xcrun','clang++','-DOR_PROTO_DLL=','-arch',a.arch,'-std=c++17','-mmacosx-version-min=14.0',
  '-I'+str(build),'-I'+str(src),'-isystem',str(sdk/'include'),str(HERE/'main.cc'),'-L'+str(sdk/'lib'),
  str(build/'lib/libortools.dylib'),'-lprotobuf','-Wl,-dead_strip_dylibs',*sorted((sdk/'lib').glob('libabsl_*.dylib')),'-o',str(helper)],check=True)
 subprocess.run([sys.executable,str(HERE/'package-runtime.py'),str(sdk),str(helper),str(contents)],check=True)
notices=contents/'Resources'/'CP-SAT-Licenses';source=HERE/'licenses'
if not source.is_dir() or not (source/'SHA256SUMS').is_file():raise SystemExit('Missing audited upstream license inventory')
for row in (source/'SHA256SUMS').read_text().splitlines():
 expected,name=row.split(None,1);name=name.strip();file=source/name
 if pathlib.PurePath(name).name!=name or not file.is_file() or digest(file)!=expected:raise SystemExit(f'License checksum mismatch: {name}')
if any(line.startswith('MISSING\t') for line in (source/'sources.tsv').read_text().splitlines()):raise SystemExit('Unresolved upstream license text')
shutil.copytree(source,notices/'upstream',dirs_exist_ok=True)
readme=HERE/'THIRD-PARTY.md'
if readme.exists():shutil.copy2(readme,notices/'THIRD-PARTY.md')
