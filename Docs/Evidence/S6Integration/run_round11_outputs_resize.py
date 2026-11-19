import json,subprocess,sys,hashlib,re,datetime
from pathlib import Path
e=Path(__file__).resolve().parent/'GUI';i=json.loads((e/'launch-input-11.json').read_text());steps=[];files=[];out=Path(json.loads((e/'output-directory.json').read_text())['path'])
def call(name,*args):
 r=subprocess.run([sys.executable,'-B',str(e.parent/'gui_run_31.py'),name,*args],timeout=40);steps.append({'name':name,'exit_code':r.returncode})
 if r.returncode:raise RuntimeError(name+' refused; stopped')
 return (e/(name+'.log')).read_text()
def rows():return [json.loads(x) for x in (e/'round11-output.jsonl').read_text().splitlines()]
def identity(x):return [x[k] for k in ['sessionID','documentID','generation','stateID','sourceURL','isDirty']]
source=identity(json.loads((e/'round11r2-result.json').read_text())['prepare'])
def export(n,extension,basename,expected):
 assert not (out/basename).exists()
 call(n+'-menu','press-app-path-owned','0/1/6/0/22/0/'+('0' if extension=='png' else '1'),'PNG 图片…' if extension=='png' else '向量 PDF…','导出当前视图')
 for a in range(4):
  text=call(n+'-panel-'+str(a),'inspect-app')
  if 'title=Save' in text:break
 else:raise RuntimeError('Save did not appear in bounded observation')
 prepare=next(x for x in reversed(rows()) if x['event']=='export.prepare')
 m=re.search(r'viewport=Optional\(\(([-0-9.]+), ([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\)\)',prepare['detail']);assert m
 viewport=list(map(float,m.groups()));assert viewport[0]>0 and viewport[1]>0;assert viewport[2:]==expected,(viewport,expected)
 call(n+'-save','save-png-in-evidence','默认运行图.'+extension,basename)
 events=[x for x in rows() if x.get('selectedURL')==str(out/basename)]
 assert [x['event'] for x in events]==['export.selected','export.written'];assert all(identity(x)==source for x in events)
 assert hashlib.sha256(Path(i['file']).read_bytes()).hexdigest()==i['sha256']
 files.append({'path':str(out/basename),'sha256':hashlib.sha256((out/basename).read_bytes()).hexdigest(),'viewport':viewport,'prepare':prepare,'events':events})
try:
 call('round11r3-03-active','inspect-controls-active')
 export('round11r3-04','png','round07-native-scrolled-final.png',[558,594.5])
 call('round11r3-05-resize','resize-owned')
 text=call('round11r3-06-resized-area','inspect-element-owned','S5-R1','0/0/0/2/0/0/7')
 m=re.search(r'AXFrame=.*?w:([0-9.]+) h:([0-9.]+)',text);assert m,text
 size=list(map(float,m.groups()));assert size!=[558,594.5]
 call('round11r3-07-resized-capture','capture-owned',str(e/'round11-resized.png'))
 export('round11r3-08','pdf','round07-native-resized-final.pdf',size)
 export('round11r3-09','png','round07-native-resized-final.png',size)
 result={'status':'passed','steps':steps,'files':files,'resized_visible_size':size,'source_identity':source,'binary_sha256':i['binary_sha256'],'source_sha256':i['sha256']}
except Exception as error:result={'status':'failed_or_blocked','error':repr(error),'steps':steps,'files':files}
with (e/'round11r3-result.json').open('x') as f:json.dump(result,f,ensure_ascii=False,indent=2)
print(json.dumps(result,ensure_ascii=False))
if result['status']!='passed':sys.exit(1)
