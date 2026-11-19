from pathlib import Path
import json,subprocess,os,hashlib
r=Path(__file__).resolve().parents[4];e=Path(__file__).parent;out=e/'UserNativeRead';probe=Path('/private/tmp/qetrc-s6-widget-9rb1bko9/time_integration_probe');assert hashlib.sha256(probe.read_bytes()).hexdigest()=='de71484fae4e8cba2e936a0340b4d11bff948b6fc1b14c1ac2bc262ed3f45031'
env=os.environ.copy();env.update(QT_QPA_PLATFORM='offscreen',QT_PLUGIN_PATH=str(probe.parent/'plugins'),QT_QPA_PLATFORM_PLUGIN_PATH=str(probe.parent/'plugins/platforms'));results=[]
for i,p in enumerate(sorted((r/'map').glob('*.pyetgr')),1):
 raw=p.read_bytes();doc=json.loads(raw);data=json.dumps({'document':doc},ensure_ascii=False).encode();q=subprocess.run([str(probe)],input=data,capture_output=True,env=env);(out/(str(i)+'.stdout.json')).open('xb').write(q.stdout);(out/(str(i)+'.stderr.log')).open('xb').write(q.stderr);assert q.returncode==0,(p.name,q.stderr)
 d=json.loads(q.stdout);assert len(d['trains'])==len(doc['trains']);assert hashlib.sha256(p.read_bytes()).hexdigest()==hashlib.sha256(raw).hexdigest()
 results.append({'file':p.name,'input_sha256':hashlib.sha256(raw).hexdigest(),'actual_probe_exit':q.returncode,'trains':len(d['trains']),'qetrc_version':doc.get('qetrc_version'),'qetrc_release':doc.get('qetrc_release'),'GUI':False,'source_unchanged':True})
(out/'results.json').open('x').write(json.dumps(results,ensure_ascii=False,indent=2));print(json.dumps(results,ensure_ascii=False,indent=2))
