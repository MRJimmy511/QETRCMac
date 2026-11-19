import json,subprocess,sys,datetime,hashlib,re
from pathlib import Path
e=Path(__file__).resolve().parent/'GUI';i=json.loads((e/'launch-input-11.json').read_text());steps=[]
def call(name,*args):
 r=subprocess.run([sys.executable,'-B',str(e.parent/'gui_run_30.py'),name,*args],timeout=40);steps.append({'name':name,'exit_code':r.returncode})
 if r.returncode:raise RuntimeError(name+' refused; stopped')
 return (e/(name+'.log')).read_text()
try:
 subprocess.run(['/usr/bin/open','-a',i['application'],i['file']],check=True)
 call('round11r2-01-active','inspect-controls-active')
 call('round11r2-02-scroll-x','scroll-owned','0/0/0/2/0/0/7/0','AXHorizontalOrientation','0.5')
 call('round11r2-03-scroll-y','scroll-owned','0/0/0/2/0/0/7/1','AXVerticalOrientation','0.5')
 call('round11r2-04-scrolled','capture-owned',str(e/'round11-scrolled.png'))
 call('round11r2-05-current-pdf','press-app-path-owned','0/1/6/0/22/0/1','向量 PDF…','导出当前视图')
 for n in range(4):
  text=call('round11r2-06-panel-'+str(n),'inspect-app')
  if 'title=Save' in text:break
 else:raise RuntimeError('No native Save in bounded observation')
 records=[json.loads(x) for x in (e/'round11-output.jsonl').read_text().splitlines()];prepare=next(x for x in reversed(records) if x['event']=='export.prepare')
 print(prepare)
 m=re.search(r'viewport=Optional\(\(([-0-9.]+), ([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\)\)',prepare['detail']);assert m,prepare
 v=list(map(float,m.groups()));assert v[0]>0 and v[1]>0 and v[2]>0 and v[3]>0,v
 call('round11r2-07-save','save-png-in-evidence','默认运行图.pdf','round07-native-scrolled-final.pdf')
 assert hashlib.sha256(Path(i['file']).read_bytes()).hexdigest()==i['sha256']
 result={'status':'passed','viewport':v,'prepare':prepare,'steps':steps}
except Exception as error:result={'status':'failed_or_blocked','error':repr(error),'steps':steps}
with (e/'round11r2-result.json').open('x') as f:json.dump(result,f,ensure_ascii=False,indent=2)
print(result)
if result['status']!='passed':sys.exit(1)
