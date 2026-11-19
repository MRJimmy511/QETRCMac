import json,subprocess,sys,re,hashlib,shutil,datetime,copy
from pathlib import Path
r=Path(__file__).resolve().parents[3];e=r/'Docs/Evidence/S6Integration/GUI'
i=json.loads((e/'launch-input-07.json').read_text());file=Path(i['file']);before=json.loads(file.read_text())
assert len(before['trains'])==1 and before['trains'][0]['timetable'][1]['cfsj']=='00:27:32'
steps=[]
def invoke(name,*args):
 p=subprocess.run([sys.executable,'-B',str(e.parent/'gui_run_20.py'),name,*args],timeout=30)
 steps.append({'name':name,'exit_code':p.returncode})
 if p.returncode:raise RuntimeError(name+' refused; later actions not executed')
 return (e/(name+'.log')).read_text()
baseline=['00:10:01','00:10:31','00:25:01','00:27:32','00:40:01','00:40:31']
shifted=['00:10:02','00:10:32','00:25:02','00:27:33','00:40:01','00:40:31']
def inspect(name,expected):
 text=invoke(name,'inspect-controls')
 actual=re.findall(r'role=AXTextField title= description=(?:到达时刻|出发时刻) value=([^\s]+)',text)
 assert actual==expected and 'value=1 / 1 列车' in text,(name,actual)
try:
 inspect('round07-mod-01-before',baseline)
 invoke('round07-mod-02-command-shift','drag-scene-point','286.08','130','0.04','commandShift')
 inspect('round07-mod-03-after',shifted)
 invoke('round07-mod-04-undo','press-command','撤销');inspect('round07-mod-05-undone',baseline)
 invoke('round07-mod-06-noop','drag-scene-point','286.08','130','0')
 inspect('round07-mod-07-after-noop',baseline)
 invoke('round07-mod-08-redo','press-command','重做');inspect('round07-mod-09-redone',shifted)
 invoke('round07-mod-10-save','press-command','保存')
 after=json.loads(file.read_text())
 assert [value for stop in after['trains'][0]['timetable'] for value in [stop['ddsj'],stop['cfsj']]]==shifted
 a,b=copy.deepcopy(before),copy.deepcopy(after)
 for doc in [a,b]:
  for stop in doc['trains'][0]['timetable']:
   stop.pop('ddsj');stop.pop('cfsj')
 assert a==b,'Unexpected non-time field change'
 shutil.copyfile(file,e/'round07-modifier-saved.pyetgr')
 invoke('round07-mod-11-capture','capture-owned',str(e/'round07-modifier-saved.png'))
 invoke('round07-mod-12-close','press-command','关闭窗口')
 subprocess.run(['/usr/bin/open','-a',i['application'],i['file']],check=True)
 inspect('round07-mod-13-reopened',shifted)
 result={'status':'passed','steps':steps,'binary_sha256':i['binary_sha256'],'file_sha256':hashlib.sha256(file.read_bytes()).hexdigest()}
except Exception as error:result={'status':'failed_or_blocked','steps':steps,'error':str(error)}
finally:
 result['ended']=datetime.datetime.now().astimezone().isoformat()
 with (e/'round07-modifier-result.json').open('x') as f:json.dump(result,f,ensure_ascii=False,indent=2)
 print(json.dumps(result,ensure_ascii=False))
if result['status']!='passed':sys.exit(1)
