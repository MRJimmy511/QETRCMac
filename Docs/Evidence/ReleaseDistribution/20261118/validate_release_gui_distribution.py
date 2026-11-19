from pathlib import Path
import json,subprocess,datetime,hashlib,time,shutil
r=Path(__file__).resolve().parents[4];e=Path(__file__).parent;helper='/private/tmp/qetrc-release-build-1zw4bf8r/release_gui';app='/private/tmp/qetrc-release-build-1zw4bf8r/InstalledFinal/qETRC.app';scratch=Path('/private/tmp/qetrc-release-build-1zw4bf8r');out=e/'GUIValidationDistribution';out.mkdir();records=[]
def run(label,op,*args):
 cmd=[helper,op,app,*map(str,args)];start=datetime.datetime.now().astimezone().isoformat();p=subprocess.run(cmd,capture_output=True);(out/(label+'.log')).open('xb').write(p.stdout+p.stderr);(out/(label+'.json')).open('x').write(json.dumps({'argv':cmd,'start':start,'end':datetime.datetime.now().astimezone().isoformat(),'exit_code':p.returncode},ensure_ascii=False,indent=2));assert p.returncode==0,(label,(p.stdout+p.stderr).decode());return p.stdout.decode()
def verifywindow(label,x):
 # Read-only deterministic polling for actual load completion, no blind clicks.
 for attempt in range(12):
  text=run(label+'-'+str(attempt),'inspect')
  if 'count=1' in text and 'WINDOW title='+x['line'] in text and 'value='+str(x['trains'])+' 列车' in text and 'value='+str(x['stations'])+' 个车站' in text:return text
  time.sleep(.15)
 raise RuntimeError('expected actual document/count not observed')
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def semantic(d):
 line=d['line'];tr=[]
 for t in d['trains']:
  tr.append({k:t.get(k,'') for k in ['checi','sfz','zdz','type','passenger'] }|{'timetable':[{k:s.get(k,'') for k in ['zhanming','ddsj','cfsj','track','note']} for s in t['timetable']]})
 return {'name':line['name'],'stations':[(s['zhanming'],s['licheng']) for s in line['stations']],'trains':tr}
for i,x in enumerate(json.loads((e/'testdata-summary-distribution.json').read_text())):
 prefix=x['id'];file=scratch/'FinalDistributionFiles'/x['file'];before=json.loads(file.read_text());assert digest(file)==x['sha256'];beforestat=file.stat();shutil.copy2(file,out/(prefix+'-before.pyetgr'))
 run(prefix+'-launch','launch',file)
 text=verifywindow(prefix+'-opened',x)
 run(prefix+'-hide-inspector','button','检查器')
 run(prefix+'-fit-scale','fit-scale')
 run(prefix+'-capture-open','capture',e/('gui-distribution-'+prefix+'-open.png'))
 if prefix=='03':
  run(prefix+'-quit-readonly','menu','qETRC','退出qETRC');time.sleep(.35)
  run(prefix+'-relaunch-readonly','launch',file);verifywindow(prefix+'-reopened-readonly',x)
  run(prefix+'-capture-reopen-readonly','capture',e/('gui-distribution-'+prefix+'-reopen-readonly.png'));run(prefix+'-quit-final-readonly','menu','qETRC','退出qETRC')
  records.append({'id':prefix,'input_sha256':x['sha256'],'actual_GUI_open_reopen':True,'save_reopen':'PENDING: native Save panel focus blocked; user confirmed unable to operate','trains':x['trains'],'stations':x['stations']});(out/(prefix+'-result.json')).open('x').write(json.dumps(records[-1],ensure_ascii=False,indent=2));continue
 run(prefix+'-save','menu','文件','保存')
 # Save service is synchronous; wait for observed physical write, not UI star heuristics.
 for attempt in range(15):
  if file.stat().st_mtime_ns!=beforestat.st_mtime_ns:break
  time.sleep(.1)
 assert file.stat().st_mtime_ns!=beforestat.st_mtime_ns,'Save did not write target file'
 saved=json.loads(file.read_text());assert semantic(before)==semantic(saved),'business content changed after save'
 shutil.copy2(file,out/(prefix+'-after-save.pyetgr'))
 run(prefix+'-quit','menu','qETRC','退出qETRC')
 # Public launch completion and exact-path process identity guard protect from old callbacks.
 time.sleep(.35)
 run(prefix+'-relaunch','launch',file)
 verifywindow(prefix+'-reopened',x)
 run(prefix+'-capture-reopen','capture',e/('gui-distribution-'+prefix+'-reopen.png'))
 run(prefix+'-quit-final','menu','qETRC','退出qETRC')
 time.sleep(.35)
 records.append({'id':prefix,'file':str(file),'input_sha256':x['sha256'],'saved_sha256':digest(file),'physical_write_observed':True,'business_semantic_equal':True,'actual_GUI_open_save_quit_reopen':True,'stations':x['stations'],'trains':x['trains']});(out/(prefix+'-result.json')).open('x').write(json.dumps(records[-1],ensure_ascii=False,indent=2));print(json.dumps(records[-1],ensure_ascii=False),flush=True)
(out/'results.json').open('x').write(json.dumps(records,ensure_ascii=False,indent=2))
