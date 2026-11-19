#!/usr/bin/env python3
"""Seal final recovery inputs and evidence without staging or Git mutation."""
import pathlib,hashlib,tarfile,json,subprocess,datetime
r=pathlib.Path(__file__).resolve().parents[3];e=r/'Docs/Evidence/S4Integration';d=e/'15-final-delivery';d.mkdir(exist_ok=False)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
source=e/'14-full-runtime-order/source-test-inputs.sha256';lines=source.read_text().splitlines();entries=[]
for line in lines:
    digest,name=line.split('  ',1);p=r/name;assert sha(p)==digest,name;entries.append((name,digest))
(d/'source-test-inputs.sha256').write_bytes(source.read_bytes())
archive=d/'source-test-inputs.tar.gz'
with tarfile.open(archive,'x:gz') as a:
    for name,_ in entries:a.add(r/name,arcname=name,recursive=False)
with tarfile.open(archive) as a:
    members={m.name:m for m in a.getmembers()};assert len(members)==len(entries)
    for name,h in entries:assert hashlib.sha256(a.extractfile(members[name]).read()).hexdigest()==h
reports=[r/'Docs/S4IntegrationAcceptance.md',r/'Docs/S4IntegrationAstraReview.md']
files=sorted([p for p in e.rglob('*') if p.is_file() and not p.is_relative_to(d)]+reports)
with (d/'evidence.sha256').open('x') as f:
    for p in files:f.write(sha(p)+'  '+str(p.relative_to(r))+'\n')
git=lambda *args:subprocess.check_output(['git',*args],cwd=r,text=True)
diff=subprocess.run(['git','diff','--check'],cwd=r,capture_output=True,text=True);assert diff.returncode==0
assert not git('diff','--cached','--name-only').strip()
(d/'git-status.txt').write_text(git('status','--short','--untracked-files=all'))
(d/'working.diff').write_text(git('diff','--binary'));(d/'staged.diff').write_text(git('diff','--cached','--binary'))
(d/'diff-check.log').write_text(diff.stdout+diff.stderr)
result={'sealed_at':datetime.datetime.now().astimezone().isoformat(),'head':git('rev-parse','HEAD').strip(),
        'source_test_files':len(entries),'input_manifest_sha256':sha(source),'recovery_archive_sha256':sha(archive),
        'evidence_files':len(files),'evidence_manifest_sha256':sha(d/'evidence.sha256'),
        'reports':{str(p.relative_to(r)):sha(p) for p in reports},'staged_files':[],'diff_check_exit_code':0,'committed':False,'pushed':False,
        'live_reference_environment':'Seven temporary Qt probes and temporary GUI app currently unavailable; archived successful execution verified against unchanged inputs; rebuild and verify new identities before live rerun'}
(d/'delivery.json').write_text(json.dumps(result,ensure_ascii=False,indent=2))
print(json.dumps(result,ensure_ascii=False,indent=2))
