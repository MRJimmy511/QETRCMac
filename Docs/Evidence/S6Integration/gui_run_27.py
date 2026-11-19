import os,sys,json,subprocess,datetime,hashlib
from pathlib import Path
r=Path(__file__).resolve().parents[3];e=r/'Docs/Evidence/S6Integration/GUI';identity=json.loads((e/'launch-input-08-tile.json').read_text())
name=sys.argv[1];cmd=['swift',str(e.parent/'native_gui_round24.swift'),*sys.argv[2:]]
env=os.environ.copy();env['QETRC_S6_GUI_EXECUTABLE']=identity['executable']
started=datetime.datetime.now(datetime.timezone.utc).isoformat()
with (e/(name+'.log')).open('xb') as log:p=subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,env=env)
record={'started':started,'ended':datetime.datetime.now(datetime.timezone.utc).isoformat(),'argv':cmd,'exit_code':p.returncode,'binary_sha256':hashlib.sha256(Path(identity['executable']).read_bytes()).hexdigest(),'file':identity['file'],'file_sha256':hashlib.sha256(Path(identity['file']).read_bytes()).hexdigest() if Path(identity['file']).is_file() else None}
(e/(name+'.json')).write_text(json.dumps(record,ensure_ascii=False,indent=2)+'\n');print(json.dumps(record,ensure_ascii=False));raise SystemExit(p.returncode)
