"""Native subprocess protocol smoke and cancellation regression; build-time test."""
import json, pathlib, subprocess, time, tempfile, sys, os
helper=pathlib.Path(sys.argv[1]).resolve();model=pathlib.Path(sys.argv[2]).resolve()
with tempfile.TemporaryDirectory(prefix='qetrc-cpsat-protocol.') as temp:
 p=pathlib.Path(temp)
 def run(name,body,expected):
  f=p/(name+'.json');f.write_text(json.dumps(body));t=time.monotonic();r=subprocess.run([str(helper),'--model',str(f),'--time','5','--workers','2'],capture_output=True,text=True,timeout=15);v=json.loads(r.stdout);assert r.returncode==0 and v['status']==expected and (v['values']==[] if expected not in ('OPTIMAL','FEASIBLE') else True),(name,r.stdout,r.stderr);print(name,v['status'],f'{time.monotonic()-t:.3f}s')
 run('infeasible',{'variables':[{'domain':['0','0']}],'constraints':[{'linear':{'vars':[0],'coeffs':['1'],'domain':['1','1']}}]},'INFEASIBLE')
 run('invalid',{'variables':[{'domain':['1','0']}]},'MODEL_INVALID')
 f=p/'bad.json';f.write_text('{bad JSON');r=subprocess.run([str(helper),'--model',str(f)],capture_output=True,text=True,timeout=15);assert r.returncode!=0 and not r.stdout;print('malformed JSON rejected',r.returncode)
 r=subprocess.run([str(helper),'--model',str(model),'--time','0.000001','--workers','2'],capture_output=True,text=True,timeout=20);v=json.loads(r.stdout);assert r.returncode==0 and v['status']=='UNKNOWN' and v['values']==[],(r.stdout,r.stderr);print('tiny time limit',v['status'],v['wall_seconds'])
 child=subprocess.Popen([str(helper),'--model',str(model),'--time','30','--workers','2'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL);time.sleep(.3);t=time.monotonic();child.terminate();rc=child.wait(timeout=3);assert rc!=0;print('cancel',rc,f'{time.monotonic()-t:.3f}s')
