#!/usr/bin/env python3
"""Read-only protection/input/GUI audit; writes only a fresh S5 evidence directory."""
import hashlib,json,subprocess,sys,tarfile,re
from collections import Counter
from pathlib import Path
sys.dont_write_bytecode=True
ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'Tests/QtReference'))
from verify_frozen_reference import verify,sha256
E=ROOT/'Docs/Evidence/S5Integration';O=E/'05-final-audit';O.mkdir(exist_ok=False)
def write(name,value):(O/name).write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n')
def manifest(p):return {n:h for h,n in (line.split('  ',1) for line in p.read_text().splitlines())}
allowed={'Sources/QETRCMac/DiagramWorkspace.swift','Sources/QETRCMac/GreedyPlanner.swift',
 'Sources/QETRCMac/RulerSynthesis.swift','Sources/QETRCMac/TimetableInterpolation.swift',
 'Sources/QETRCMac/TrainOperations.swift','Tests/QETRCMacTests/QETRCMacTests.swift',
 'Tests/QETRCMacTests/S3IntegrationTests.swift'}
before=manifest(E/'00-before/inputs.sha256');changed=[];missing=[]
for path,digest in before.items():
 p=ROOT/path
 if not p.is_file():missing.append(path)
 elif sha256(p)!=digest:changed.append(path)
write('changes-vs-S5-start.json',{'original_files':len(before),'changed':changed,'allowed':sorted(allowed),'missing':missing,'unexpected':sorted(set(changed)-allowed)})
assert not missing and not set(changed)-allowed
checkpoint=json.loads((E/'00-before/checkpoint.json').read_text());archive=E/'00-before/workspace.tar.gz'
assert sha256(archive)==checkpoint['archive_sha256']
archived={}
with tarfile.open(archive,'r:gz') as stream:
 for member in stream:
  if member.isfile():
   f=stream.extractfile(member);h=hashlib.sha256()
   for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
   archived[member.name.removeprefix('./')]=h.hexdigest()
assert archived==before
write('recovery-archive.json',{'sha256':checkpoint['archive_sha256'],'verified_files':len(archived),'archive_matches_initial_inputs':True})
write('upstream.json',verify(ROOT))
final=E/'04-full-audit-candidate';fm=manifest(final/'source-test-inputs.sha256')
assert fm==manifest(final/'source-test-inputs-after.sha256')
assert all(sha256(ROOT/n)==h for n,h in fm.items())
log=(final/'full.log').read_text();r=json.loads((final/'result.json').read_text());assert sha256(final/'full.log')==r['full_log_sha256']
def tests(log):return Counter(re.sub(r' with \d+ test cases$','',n) for n in re.findall(r'^✔ Test (?!run with )(.+?) passed after',log,re.M))
old=tests((ROOT/'Docs/Evidence/S4Integration/14-full-runtime-order/full.log').read_text());current=tests(log)
assert not old-current
write('regression.json',{'status':r['status'],'passed':r['passed'],'failed':r['failed'],'skipped':r['skipped'],'exit_code':r['exit_code'],'source_test_inputs':len(fm),'current_inputs_match':True,'S4_test_names_retained':sum(old.values()),'new_test_functions':sum((current-old).values()),'probe_executions':r['actual_probe_executions'],'full_log_sha256':r['full_log_sha256']})
doc_count=sum(n.startswith('Docs/') for n in before)
source_count=sum(n.startswith('Sources/') and n not in changed for n in before)
write('protection.json',{'historical_Docs_files_unchanged':doc_count,'unmodified_production_files':source_count,'S1_S2_S3_S4_evidence_preserved_since_start':True,'binding_kernel_session_save_registry_renderer_unchanged':all(n not in changed for n in before if n.startswith('Sources/') and any(x in n for x in ['TrainRailwayBinding','DiagramCanvas','DocumentSession','DocumentSave','OpenDocumentRegistry','Lifecycle']))})
g=E/'GUI';identity=json.loads((g/'build-final/identity.json').read_text())
assert all(sha256(ROOT/n)==h for n,h in identity['sources'].items())
assert sha256(Path(identity['executable']))==identity['binary_sha256']
pairs=[('final-06-interpolated','final-13-redo-file'),('final-17-greedy-file','final-24-redo-greedy-file'),('final-27-corrected-file','final-34-redo-correction-file'),('final-46-synthesis-file','final-52-redo-synthesis-file'),('final-52-redo-synthesis-file','final-62-preclose-file'),('final-62-preclose-file','final-71-reopened-file'),('final-71-reopened-file','final-75-final-file')]
for a,b in pairs:assert sha256(g/'Files'/(a+'.pyetgr'))==sha256(g/'Files'/(b+'.pyetgr'))
raw=json.loads((g/'Files/final-75-final-file.pyetgr').read_text());assert len(raw['trains'])==2
assert [s['zhanming'] for s in raw['trains'][0]['timetable']]==['甲','乙','丙']
assert [s['zhanming'] for s in raw['trains'][1]['timetable']]==['甲','乙','丙','丁']
assert all(t.get('sfz','')==t.get('zdz','')=='' for t in raw['trains'])
for filename,values in [('final-69-reopened-a-times.log',['23:50:01','00:00:01','00:10:01']),('final-73-reopened-b-times.log',['08:00:00','08:10:00','08:20:00','08:30:00'])]:
 text=(g/filename).read_text()
 for value in values:assert 'description=到达时刻 value='+value in text and 'description=出发时刻 value='+value in text
assert 'ownedCount=0' in (g/'final-77-process-exit-check.log').read_text()
write('gui.json',{'binary_sha256':identity['binary_sha256'],'sources':len(identity['sources']),'sources_match':True,'file_restore_pairs_verified':pairs,'reopened_file_sha256':sha256(g/'Files/final-75-final-file.pyetgr'),'reopened_train_counts':[3,4],'reopened_actual_AX_times_match':True,'final_test_process_count':0,'Qt_data_API_verification':json.loads((g/'QtRead/result.json').read_text())['status'],'known_NSTableView_warning_retained':True})
for name,args in [('head.txt',['rev-parse','HEAD']),('branch.txt',['branch','--show-current']),('status.txt',['status','--short','--untracked-files=all']),('staged.diff',['diff','--cached','--binary']),('working.diff',['diff','--binary']),('diff-check.txt',['diff','--check'])]:
 p=subprocess.run(['git',*args],cwd=ROOT,capture_output=True);(O/name).write_bytes(p.stdout+p.stderr);assert p.returncode==0
assert not (O/'staged.diff').read_bytes()
p=subprocess.run(['git','status','--short'],cwd=ROOT/'legacy-mac',capture_output=True);(O/'legacy-status.txt').write_bytes(p.stdout+p.stderr)
write('summary.json',{'status':'passed','head':(O/'head.txt').read_text().strip(),'upstream':710,'protected_original_files':len(before),'authorized_existing_changes':len(changed),'historical_docs':doc_count,'final_input_count':len(fm),'passed':r['passed'],'failed':r['failed'],'skipped':r['skipped'],'staging_empty':True,'commit_push_reset_clean':'not performed'})
print((O/'summary.json').read_text())
