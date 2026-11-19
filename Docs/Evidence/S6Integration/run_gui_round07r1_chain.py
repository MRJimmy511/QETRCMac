import json,subprocess,sys,hashlib,shutil,datetime
from pathlib import Path
r=Path(__file__).resolve().parents[3];e=r/'Docs/Evidence/S6Integration/GUI'
i=json.loads((e/'launch-input-07.json').read_text());file=Path(i['file'])
assert hashlib.sha256(file.read_bytes()).hexdigest()==i['sha256']
shutil.copyfile(file,e/'round07r1-before-input.pyetgr')
steps=[]
def invoke(name,*args):
 cmd=[sys.executable,'-B',str(e.parent/'gui_run_20.py'),name,*args]
 p=subprocess.run(cmd,timeout=30)
 steps.append({'name':name,'exit_code':p.returncode})
 if p.returncode:raise RuntimeError(name+' refused; no later actions executed')
 return (e/(name+'.log')).read_text()
def clock(name,value):
 text=invoke(name,'inspect-controls')
 assert 'value=1 / 1 列车' in text and 'title=S5-R1' in text and ('description=出发时刻 value='+value) in text,name+' unexpected Inspector'
try:
 invoke('round07r1-03-one-second-drag','drag-scene-point','286.04','130','0.04')
 clock('round07r1-04-after-drag','00:27:32')
 invoke('round07r1-05-undo','press-command','撤销');clock('round07r1-06-after-undo','00:27:31')
 invoke('round07r1-07-redo','press-command','重做');clock('round07r1-08-after-redo','00:27:32')
 invoke('round07r1-09-save','press-command','保存')
 saved=json.loads(file.read_text());assert len(saved['trains'])==1;assert saved['trains'][0]['timetable'][1]['cfsj']=='00:27:32'
 assert saved['trains'][0]['timetable'][1]['note']=='S6保留' and saved['trains'][0]['timetable'][1]['track']=='1'
 assert saved['trains'][0].get('sfz','')=='' and saved['trains'][0].get('zdz','')==''
 shutil.copyfile(file,e/'round07r1-after-save.pyetgr')
 invoke('round07r1-10-saved-capture','capture-owned',str(e/'round07r1-saved.png'))
 invoke('round07r1-11-close','press-command','关闭窗口')
 records=[json.loads(line) for line in (e/'round07r1-lifecycle.jsonl').read_text().splitlines()]
 assert any(x.get('event')=='window-closed' for x in records)
 cmd=['/usr/bin/open','-a',i['application'],i['file']]
 p=subprocess.run(cmd,capture_output=True,text=True,check=True)
 (e/'round07r1-12-reopen.json').write_text(json.dumps({'argv':cmd,'exit_code':p.returncode,'stdout':p.stdout,'stderr':p.stderr},indent=2)+'\n')
 clock('round07r1-13-after-reopen','00:27:32')
 invoke('round07r1-14-reopened-capture','capture-owned',str(e/'round07r1-reopened.png'))
 result={'status':'passed','steps':steps,'binary_sha256':i['binary_sha256'],'saved_sha256':hashlib.sha256(file.read_bytes()).hexdigest()}
except Exception as error:
 result={'status':'failed_or_blocked','steps':steps,'error':str(error)}
finally:
 result['ended']=datetime.datetime.now().astimezone().isoformat()
 (e/'round07r1-chain-result.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
 print(json.dumps(result,ensure_ascii=False))
if result['status']!='passed':sys.exit(1)
