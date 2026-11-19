#!/usr/bin/env python3
"""Read-only project capture; writes only into the new closure evidence directory."""
import datetime, hashlib, json, os, stat, subprocess, sys, tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
DEST = Path(__file__).resolve().parent
FROZEN = DEST.relative_to(ROOT)
EXCLUDED_ROOTS = {'.git','.build','.swiftpm','dist','DerivedData','.codex','.agents','.aws','.vscode'}
EXCLUDED_CACHE_NAMES = {'__pycache__','.pytest_cache'}

def digest(path):
    result=hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda:stream.read(1024*1024),b''):result.update(chunk)
    return result.hexdigest()

def put(name,value):
    with (DEST/name).open('x') as stream:json.dump(value,stream,ensure_ascii=False,indent=2)

def command(name,args):
    with (DEST/(name+'.stdout')).open('xb') as out,(DEST/(name+'.stderr')).open('xb') as err:
        result=subprocess.run(args,cwd=ROOT,stdout=out,stderr=err)
    if result.returncode:raise RuntimeError(f'{name} exit {result.returncode}; original files preserved')

started=datetime.datetime.now().astimezone().isoformat()
head=subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()
assert not subprocess.check_output(['git','diff','--cached'],cwd=ROOT)
records=[];directories=[];excluded=[]
for base,dirs,files in os.walk(ROOT,followlinks=False):
    relbase=Path(base).relative_to(ROOT)
    kept=[]
    for name in sorted(dirs):
        relative=relbase/name;path=ROOT/relative
        omit=(len(relative.parts)==1 and name in EXCLUDED_ROOTS) or name in EXCLUDED_CACHE_NAMES or relative==FROZEN
        if omit:excluded.append({'path':str(relative),'reason':'current snapshot destination' if relative==FROZEN else 'build/cache/Git-internals/private configuration; original retained'});continue
        if path.is_symlink():records.append({'path':str(relative),'type':'symlink','target':os.readlink(path)})
        else:kept.append(name);directories.append(str(relative))
    dirs[:]=kept
    for name in sorted(files):
        relative=relbase/name;path=ROOT/relative
        if name=='.env' or name.startswith('.env.'):
            excluded.append({'path':str(relative),'reason':'private environment file; original retained'});continue
        info=path.lstat()
        if stat.S_ISLNK(info.st_mode):records.append({'path':str(relative),'type':'symlink','target':os.readlink(path)})
        elif stat.S_ISREG(info.st_mode):records.append({'path':str(relative),'type':'file','bytes':info.st_size,'sha256':digest(path),'mode':stat.S_IMODE(info.st_mode)})
        else:raise RuntimeError(f'Unexpected special file {relative}; no data discarded')
records.sort(key=lambda x:x['path'])
put('worktree-inputs.json',{'started':started,'files_and_links':records,'directories':sorted(directories),'exclusions':excluded})
with (DEST/'worktree-inputs.sha256').open('x') as stream:
    for row in records:
        if row['type']=='file':stream.write(row['sha256']+'  '+row['path']+'\n')
print(f'Captured manifest: {len(records)} files/links, {sum(x.get("bytes",0) for x in records)} bytes',flush=True)
command('git-bundle-create',['git','bundle','create',str(DEST/'repository.bundle'),'--all'])
command('git-bundle-verify',['git','bundle','verify',str(DEST/'repository.bundle')])
command('git-bundle-heads',['git','bundle','list-heads',str(DEST/'repository.bundle')])
print('Git history bundle created and verified; current refs/index unchanged',flush=True)
with tarfile.open(DEST/'worktree.tar.gz','x:gz',compresslevel=1) as archive:
    for relative in sorted(directories):archive.add(ROOT/relative,arcname=relative,recursive=False)
    for row in records:archive.add(ROOT/row['path'],arcname=row['path'],recursive=False)
print('Worktree archive written; checking every file member',flush=True)
expected={x['path']:x for x in records};seen=set();verified=0
with tarfile.open(DEST/'worktree.tar.gz','r:gz') as archive:
    for member in archive:
        if member.isdir():continue
        row=expected[member.name];seen.add(member.name)
        if row['type']=='symlink':assert member.issym() and member.linkname==row['target']
        else:
            assert member.isfile();value=hashlib.sha256()
            with archive.extractfile(member) as stream:
                for chunk in iter(lambda:stream.read(1024*1024),b''):value.update(chunk)
            assert value.hexdigest()==row['sha256'],member.name
        verified+=1
assert seen==set(expected)
after=[]
for row in records:
    path=ROOT/row['path']
    if row['type']=='file':assert digest(path)==row['sha256'],row['path'];after.append(row['sha256']+'  '+row['path'])
    else:assert os.readlink(path)==row['target']
with (DEST/'worktree-inputs-after.sha256').open('x') as stream:stream.write('\n'.join(after)+'\n')
assert (DEST/'worktree-inputs.sha256').read_bytes()==(DEST/'worktree-inputs-after.sha256').read_bytes()
print(f'All {verified} archive members and current input hashes verified',flush=True)

# Preserve actual runtime artifacts without modifying signatures, flags or originals.
build=json.loads((ROOT/'Docs/Evidence/S6Integration/GUI/build-candidate-11/identity.json').read_text())
probes=json.loads((ROOT/'Docs/Evidence/S6Integration/53-reference-protection-20261117/audit.json').read_text())['probes']
assert digest(Path(build['executable']))==build['binary_sha256']
runtime=[]
with tarfile.open(DEST/'reference-runtime.tar.gz','x:gz',compresslevel=1) as archive:
    application=Path(build['application'])
    archive.add(application,arcname='candidate11/'+application.name)
    runtime.append({'type':'application','original':str(application),'binary_sha256':build['binary_sha256'],'archived_binary':'candidate11/'+application.name+'/Contents/MacOS/QETRCS6Integration'})
    for name,entry in sorted(probes.items()):
        binary=Path(entry['path']);assert digest(binary)==entry['sha256'];target='probes/'+binary.name
        archive.add(binary,arcname=target,recursive=False)
        runtime.append({'type':'probe','environment':name,'original':str(binary),'sha256':entry['sha256'],'archive_path':target})
        command('dependencies-'+binary.name,['otool','-L',str(binary)])
with tarfile.open(DEST/'reference-runtime.tar.gz','r:gz') as archive:
    for entry in runtime:
        name=entry.get('archive_path',entry.get('archived_binary'));data=archive.extractfile(name).read()
        assert hashlib.sha256(data).hexdigest()==entry.get('sha256',entry.get('binary_sha256'))
put('runtime-identities.json',runtime)
assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()==head
assert not subprocess.check_output(['git','diff','--cached'],cwd=ROOT)
source_before=json.loads((DEST/'production-test-before.json').read_text())
source_after={str(p.relative_to(ROOT)):digest(p) for folder in ['Sources','Tests'] for p in sorted((ROOT/folder).rglob('*')) if p.is_file() and '__pycache__' not in p.parts}
assert source_before==source_after
for relative,value in json.loads((DEST/'metadata-before.json').read_text()).items():assert digest(ROOT/relative)==value
command('final-diff-check',['git','diff','--check'])
command('status-after',['git','status','--short','--untracked-files=all'])
command('staged-after',['git','diff','--cached','--binary'])
checksums={name:digest(DEST/name) for name in ['worktree.tar.gz','repository.bundle','reference-runtime.tar.gz','worktree-inputs.json','worktree-inputs.sha256','worktree-inputs-after.sha256']}
put('FreezeResult.json',{'status':'verified','started':started,'ended':datetime.datetime.now().astimezone().isoformat(),'head':head,'branch':subprocess.check_output(['git','branch','--show-current'],cwd=ROOT,text=True).strip(),'project_file_members':len(records),'project_regular_files':sum(x['type']=='file' for x in records),'project_symlinks':sum(x['type']=='symlink' for x in records),'project_bytes_before_compression':sum(x.get('bytes',0) for x in records),'archive_members_individually_verified':verified,'inputs_identical_after_capture':True,'production_tests_unchanged':True,'metadata_unchanged_this_closure':True,'staged_empty':True,'history_bundle_verified':True,'runtime_applications':1,'runtime_probes':len(probes),'checksums':checksums,'exclusions':excluded,'runtime_scope':'Actual app and probe copies, not a complete Qt/SDK/OS image; consult preserved build identities and otool output','no_commit_push_reset_clean':True,'no_tests_rerun':True,'owner_signoff':'S6 accepted within report scope; no Windows-full-parity or release claim'})
print(json.dumps({'status':'verified','members':verified,'checksums':checksums},indent=2),flush=True)
