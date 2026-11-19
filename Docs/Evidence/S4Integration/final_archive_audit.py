#!/usr/bin/env python3
"""Read-only verification of protected inputs; write new S4 audit evidence only."""
import pathlib,hashlib,json,subprocess,re,collections,tarfile,sys
r=pathlib.Path(__file__).resolve().parents[3];sys.path.insert(0,str(r/'Tests/QtReference'));sys.dont_write_bytecode=True
from verify_frozen_reference import verify
# Archived execution evidence remains verifiable when temporary executables expire.
d=r/'Docs/Evidence/S4Integration/final-audit-complete';d.mkdir(exist_ok=False)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def read_manifest(p):
    return dict((name,digest) for digest,name in (line.split('  ',1) for line in p.read_text().splitlines() if line))
def check(values):
    bad=[name for name,h in values.items() if not (r/name).is_file() or sha(r/name)!=h]
    return {'count':len(values),'matched':len(values)-len(bad),'changed_or_missing':bad}
before=read_manifest(r/'Docs/Evidence/S4Integration/00-before/inputs.sha256')
changed=[name for name,h in before.items() if not (r/name).is_file() or sha(r/name)!=h]
history={n:h for n,h in before.items() if n.startswith('Docs/')}
old_sources={n:h for n,h in before.items() if n.startswith('Sources/')}
unchanged_sources={n:h for n,h in old_sources.items() if n not in changed}
new_sources=[str(p.relative_to(r)) for p in (r/'Sources').rglob('*.swift') if str(p.relative_to(r)) not in before]
new_tests=[str(p.relative_to(r)) for p in (r/'Tests').rglob('*') if p.is_file() and '__pycache__' not in p.parts and str(p.relative_to(r)) not in before]
e=r/'Docs/Evidence/S4Integration/14-full-runtime-order';result=json.loads((e/'result.json').read_text())
inputs=read_manifest(e/'source-test-inputs.sha256');after=read_manifest(e/'source-test-inputs-after.sha256')
assert inputs==after and not check(inputs)['changed_or_missing']
log=(e/'full.log').read_text();passed=re.findall(r'^✔ Test (?!run with )(.+?) passed after',log,re.M)
passed=[re.sub(r' with \d+ test cases$','',p) for p in passed]
old_log=(r/'Docs/Evidence/S3Integration/2026-10-29-complete-final/full.log').read_text()
old_passed=[re.sub(r' with \d+ test cases$','',p) for p in re.findall(r'^✔ Test (?!run with )(.+?) passed after',old_log,re.M)]
missing=list((collections.Counter(old_passed)-collections.Counter(passed)).elements())
assert not missing and len(passed)==result['passed']==563 and result['failed']==result['skipped']==result['exit_code']==0
specs=json.loads((r/'Docs/Evidence/S4Integration/12-runtime-order-reference/probe-identities-final.json').read_text())
assert len(specs)==7 and all(v['frozen_commit']=='8c83b979046224fa6152b1c45b43c61c5fedaf16' for v in specs.values())
assert sha(r/'Tests/QtReference/binding_probe.cpp')==specs['QETRC_QT_BINDING_PROBE']['source_sha256']
counts=collections.Counter();records=list((e/'invocations').glob('*.json'))
for p in records:
    record=json.loads(p.read_text());assert record['executed'] and record['exit_code']==0
    assert record['binary_sha256']==specs[record['key']]['sha256']
    for suffix,key in [('stdin','stdin_sha256'),('stdout','stdout_sha256'),('stderr','stderr_sha256')]:assert sha(p.with_suffix('.'+suffix))==record[key]
    counts[record['key']]+=1
assert dict(counts)==result['actual_probe_executions'] and sum(counts.values())==198
current_reference_artifacts={k:{'path':v['path'],'available':pathlib.Path(v['path']).is_file(),'current_hash_matches':sha(pathlib.Path(v['path']))==v['sha256'] if pathlib.Path(v['path']).is_file() else None} for k,v in specs.items()}
assert len(specs)==7
gui=r/'Docs/Evidence/S4Integration/GUI';identity=json.loads((gui/'build-order/identity.json').read_text())
gui_binary_available=pathlib.Path(identity['executable']).is_file()
if gui_binary_available:assert sha(pathlib.Path(identity['executable']))==identity['binary_sha256']
assert not check(identity['sources'])['changed_or_missing']
initial=json.loads((gui/'runtime-order-input.pyetgr').read_text());gui_stages={}
for p in sorted(gui.glob('order-*.pyetgr')):
    document=json.loads(p.read_text())
    for train in document['trains']:
        name=train['checi'][0];initial_name='S4-A' if name.startswith('S4-A') else name
        original=next(t for t in initial['trains'] if t['checi'][0]==initial_name)
        assert train['timetable']==original['timetable'] and train.get('sfz','')==original.get('sfz','') and train.get('zdz','')==original.get('zdz','')
    gui_stages[p.name]={'sha256':sha(p),'trains':[t['checi'][0] for t in document['trains']],'paths':{q['name']:q['trains'] for q in document['paths']}}
assert (gui/'order-41-final-processes.log').read_text().strip()=='PID COMM'
checkpoint=json.loads((r/'Docs/Evidence/S4Integration/00-before/checkpoint.json').read_text())
archive=r/'Docs/Evidence/S4Integration/00-before/workspace.tar.gz';assert sha(archive)==checkpoint['archive_sha256']
archive_bad=[];archive_count=0
with tarfile.open(archive) as a:
    for member in a.getmembers():
        if member.isfile():
            archive_count+=1
            if hashlib.sha256(a.extractfile(member).read()).hexdigest()!=before.get(member.name):archive_bad.append(member.name)
assert not archive_bad and archive_count==len(before)
assert not check(history)['changed_or_missing']
git=lambda *args:subprocess.check_output(['git',*args],cwd=r,text=True)
diff=subprocess.run(['git','diff','--check'],cwd=r,capture_output=True,text=True);assert diff.returncode==0
head=git('rev-parse','HEAD').strip();staged=git('diff','--cached','--name-only');assert not staged
legacy=subprocess.check_output(['git','-C','legacy-mac','status','--short'],cwd=r,text=True)
(d/'git-status.txt').write_text(git('status','--short','--untracked-files=all'))
(d/'working.diff').write_text(git('diff','--binary'))
(d/'staged.diff').write_text(git('diff','--cached','--binary'))
(d/'diff-check.log').write_text(diff.stdout+diff.stderr)
(d/'unchanged-production.sha256').write_text(''.join(h+'  '+n+'\n' for n,h in sorted(unchanged_sources.items())))
(d/'new-source-test-files.json').write_text(json.dumps({'sources':sorted(new_sources),'tests':sorted(new_tests)},ensure_ascii=False,indent=2))
audit={'head':head,'staged_files':[],'upstream':verify(r),'source_test_inputs':check(inputs),
       'historical_docs':check(history),'unchanged_production':check(unchanged_sources),
       'changed_preexisting_files':changed,'new_source_files':sorted(new_sources),'new_test_files':sorted(new_tests),
       'archive':{'files':archive_count,'bad':archive_bad,'sha256':sha(archive)},
       'regression':{'passed':len(passed),'failed':0,'skipped':0,'exit_code':0,'old_tests':len(old_passed),'missing_old_tests':missing},
       'current_reference_artifacts':current_reference_artifacts,'probe_counts':dict(counts),'full_log_sha256':sha(e/'full.log'),'input_manifest_sha256':sha(e/'source-test-inputs.sha256'),
       'GUI':{'current_binary_available':gui_binary_available,'binary_sha256':identity['binary_sha256'],'sources':check(identity['sources']),'stages':gui_stages,'processes_exited':True},
       'legacy_git_status':legacy,'diff_check_exit_code':diff.returncode,'committed':False,'pushed':False,'audit_mode':'archived successful execution verified against current unchanged source; temporary executables unavailable unless individually marked'}
(d/'audit.json').write_text(json.dumps(audit,ensure_ascii=False,indent=2))
print(json.dumps({k:v for k,v in audit.items() if k not in ['GUI','changed_preexisting_files','new_test_files','new_source_files']},ensure_ascii=False,indent=2))
