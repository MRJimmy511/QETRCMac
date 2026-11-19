from pathlib import Path
import subprocess,json,shutil,hashlib,time,datetime
r=Path(__file__).resolve().parents[4];e=Path(__file__).parent;o=e/'UserNativeGUI';o.mkdir();scratch=Path('/private/tmp/qetrc-release-build-1zw4bf8r/UserNativeFiles');scratch.mkdir();helper='/private/tmp/qetrc-release-build-1zw4bf8r/release_gui';app='/private/tmp/qetrc-release-build-1zw4bf8r/InstalledFinal/qETRC.app';results=[]
def run(name,op,*args):
 cmd=[helper,op,app,*map(str,args)];p=subprocess.run(cmd,capture_output=True);(o/(name+'.log')).open('xb').write(p.stdout+p.stderr);(o/(name+'.json')).open('x').write(json.dumps({'argv':cmd,'exit':p.returncode,'at':datetime.datetime.now().astimezone().isoformat()},ensure_ascii=False));assert p.returncode==0,(name,p.stdout.decode());return p.stdout.decode()
for i,src in enumerate(sorted((r/'map').glob('*.pyetgr')),1):
 prefix=str(i);data=src.read_bytes();sha=hashlib.sha256(data).hexdigest();d=json.loads(data);f=scratch/src.name;f.open('xb').write(data);name=d['line']['name'];trains=len(d['trains']);run(prefix+'-launch','launch',f)
 for n in range(15):
  text=run(prefix+'-inspect-'+str(n),'inspect')
  if 'WINDOW title='+name in text and 'value='+str(trains)+' 列车' in text:break
  time.sleep(.1)
 else:raise RuntimeError('User native document not confirmed')
 run(prefix+'-screenshot','capture',e/('user-native-'+prefix+'.png'));run(prefix+'-quit','menu','qETRC','退出qETRC');time.sleep(.3)
 assert hashlib.sha256(src.read_bytes()).hexdigest()==sha;assert hashlib.sha256(f.read_bytes()).hexdigest()==sha
 v={'file':src.name,'sha256':sha,'trains':trains,'actual_GUI_open':True,'actual_screenshot':'user-native-'+prefix+'.png','actual_GUI_quit':True,'source_unchanged':True,'copy_unchanged':True,'saved':False};results.append(v);(o/(prefix+'-result.json')).open('x').write(json.dumps(v,ensure_ascii=False,indent=2));print(json.dumps(v,ensure_ascii=False),flush=True)
(o/'results.json').open('x').write(json.dumps(results,ensure_ascii=False,indent=2))
