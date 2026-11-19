#!/usr/bin/env python3
"""Read original XML cells; make declared geographic excerpts, never fill clocks."""
from pathlib import Path
import json,hashlib,re,zipfile,datetime,collections
import xml.etree.ElementTree as ET
r=Path(__file__).resolve().parents[4];e=Path(__file__).resolve().parent;src=r/'map/1.成都片区运输时刻表.xlsx';expected='f0b1727199afda83b7d9aec2bdcce4c65f4a0cb14f7482cc933396e1af4931b2'
assert hashlib.sha256(src.read_bytes()).hexdigest()==expected
out=r/'dist/qETRC-Release-20261118/测试数据';out.mkdir(exist_ok=False)
ns={'m':'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}
def write(path,data):
 with path.open('x') as f:json.dump(data,f,ensure_ascii=False,indent=2)
def split(ref):
 m=re.fullmatch(r'([A-Z]+)([0-9]+)',ref);return m[1],int(m[2])
def ci(col):
 n=0
 for x in col:n=n*26+ord(x)-64
 return n
def known(raw):
 m=re.fullmatch(r'([0-9]{1,2}):([0-9]{2})(?::?([0-9]{2}))?',raw.strip())
 if not m:return None
 h,mn,s=map(int,[m[1],m[2],m[3] or '0'])
 if not(0<=h<24 and 0<=mn<60 and 0<=s<60):return None
 return f'{h:02}:{mn:02}:{s:02}'
def sec(t):
 h,m,s=map(int,t.split(':'));return h*3600+m*60+s
sheets=[]
with zipfile.ZipFile(src) as archive:
 strings=[''.join(n.itertext()) for n in ET.fromstring(archive.read('xl/sharedStrings.xml')).findall('m:si',ns)]
 rels={n.get('Id'):n.get('Target') for n in ET.fromstring(archive.read('xl/_rels/workbook.xml.rels'))}
 for sh in ET.fromstring(archive.read('xl/workbook.xml')).findall('m:sheets/m:sheet',ns):
  target=rels[sh.get('{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id')];xml=target.lstrip('/') if target.startswith('/') else 'xl/'+target;tree=ET.fromstring(archive.read(xml));cells={}
  for c in tree.findall('m:sheetData/m:row/m:c',ns):
   v=c.find('m:v',ns);value=v.text if v is not None else ''
   if c.get('t')=='s' and value:value=strings[int(value)]
   elif c.get('t')=='inlineStr':value=''.join(c.find('m:is',ns).itertext())
   if value:cells[c.get('r')]=value
  sheets.append({'name':sh.get('name'),'xml':xml,'cells':cells,'merged_cells':[n.get('ref') for n in tree.findall('m:mergeCells/m:mergeCell',ns)]})
write(e/'workbook-cells-current.json',sheets)
assert len(sheets)==166
old=json.loads((r/'Docs/Evidence/S6Integration/42-map-fixture/workbook-cells.json').read_text());assert old==sheets
blocks=[]
for sheet in sheets:
 cells=sheet['cells'];maximum=max(split(x)[1] for x in cells)
 def meta(col,row):
  ref=col+str(row)
  if ref in cells:return {'value':cells[ref].strip(),'anchor':ref,'merged':False}
  for area in sheet['merged_cells']:
   a,b=area.split(':');ac,ar=split(a);bc,br=split(b)
   if ar<=row<=br and ci(ac)<=ci(col)<=ci(bc):return {'value':cells.get(a,'').strip(),'anchor':a,'merged':True}
  return {'value':'','anchor':ref,'merged':False}
 for header in sorted(split(k)[1] for k,v in cells.items() if re.fullmatch('B[0-9]+',k) and v.strip()=='车次'):
  stations=[]
  for row in range(header+2,maximum+1):
   name=cells.get('B'+str(row),'').strip()
   if name in ['始发站','终到站','车次','列车种类'] or '时刻表' in name:break
   if name:stations.append((row,name))
  rows=[];down=0;up=0
  for ref,number in sorted(cells.items(),key=lambda pair:(split(pair[0])[1],ci(split(pair[0])[0]))):
   col,row=split(ref)
   if row!=header or ci(col)<3:continue
   times=[]
   for stationrow,name in stations:
    raw=[cells.get(col+str(stationrow+i),'') for i in [0,1]];valid=list(map(known,raw));times.append({'station':name,'refs':[col+str(stationrow),col+str(stationrow+1)],'raw':raw,'known':valid})
    if all(valid):
     delta=sec(valid[1])-sec(valid[0])
     if 0<delta<43200:down+=1
     elif -43200<delta<0:up+=1
   rows.append({'number':number.strip(),'header_cell':ref,'origin':meta(col,header-6),'destination':meta(col,header-4),'type':meta(col,header-2),'times':times})
  direction='down' if down>up else 'up' if up>down else 'unresolved'
  blocks.append({'sheet':sheet['name'],'header':header,'station_names':[n for _,n in stations],'direction':direction,'direction_evidence':{'top_before_bottom_pairs':down,'bottom_before_top_pairs':up,'policy':'two-row timetable orientation selected only by strict full-clock pairs; metadata retained; no missing hour inference'},'trains':rows})
assert len(blocks)==245
write(e/'all-blocks-extracted.json',blocks)
# Known route chainages, collected from Wikipedia. Never interpolate unknown locations.
specs=[{'id':'01','name':'兰渝_南部至南充北_真实里程节选','group':('广元西','南充北'),'stations':[('南部',0),('南充北',60)],'complete_only':True,'mileage_basis':'南部局部0；南部至龙桂35km+龙桂至南充北25km=60km，非兰州绝对里程','sources':['https://zh.wikipedia.org/wiki/南部站_(中國)','https://zh.wikipedia.org/wiki/南充北站'],'scope':'仅两端站的明确到发时刻节选，未包含中间站；不是完整广元至南充运行图'},
{'id':'02','name':'宝成_广元南至江油_密集真实时刻节选','group':('85号岔','青白江'),'stations':[('广元南',355),('江油普速场',512)],'complete_only':True,'mileage_basis':'宝成铁路路线图统一宝鸡0基准，整公里站中心里程；江油普速场沿宝成线对应江油站，不使用西成里程','sources':['https://zh.wikipedia.org/wiki/Template:宝成铁路RDT','https://zh.wikipedia.org/wiki/广元南站','https://zh.wikipedia.org/wiki/江油站'],'scope':'仅选广元南、江油普速场两处已核实站点和完整对时；中间站明示不在节选范围'},
{'id':'03','name':'成昆_汉源普雄沙马拉达_跨夜与未知时刻节选','group':('汉源','沙马拉达'),'stations':[('汉源',280),('普雄',396),('沙马拉达',441)],'complete_only':False,'mileage_basis':'成昆铁路RDT/全图及峨攀线同一成都0基准整公里里程280/396/441；普雄单站页K395+725不混入此整公里基准','sources':['https://zh.wikipedia.org/wiki/Template:成昆铁路RDT/全图','https://zh.wikipedia.org/wiki/Template:成昆铁路RDT/峨攀线'],'scope':'只含三处命名站，其他站在原始证据保留但不属于本节选；未知到发不补全，Renderer按S3安全政策拒画相关列车'}]
summary=[]
for spec in specs:
 selected=[];rejected=[];line_name='测试'+spec['id']+' · '+spec['name'].replace('_',' · ');station_names=[n for n,_ in spec['stations']]
 for block in blocks:
  names=block['station_names']
  if not names or (names[0],names[-1])!=spec['group']:continue
  for rawtrain in block['trains']:
   info={**rawtrain,'sheet':block['sheet'],'header':block['header'],'direction':block['direction'],'direction_evidence':block['direction_evidence']}
   if block['direction']=='unresolved':rejected.append({**info,'reason':'unresolved row orientation; not guessed'});continue
   chosen={t['station']:t for t in rawtrain['times'] if t['station'] in station_names}
   assert set(chosen)==set(station_names)
   ordered=station_names if block['direction']=='down' else list(reversed(station_names));stops=[];clocks=[];unknown=[];provenance=[]
   for name in ordered:
    t=chosen[name];aidx,didx=(0,1) if block['direction']=='down' else (1,0)
    stop={'zhanming':name}
    for key,idx in [('ddsj',aidx),('cfsj',didx)]:
     value=t['known'][idx]
     if value is not None:stop[key]=value;clocks.append(value)
     else:unknown.append({'station':name,'field':key,'ref':t['refs'][idx],'raw':t['raw'][idx],'state':'unknown; no hour/paired-value inference'})
    stops.append(stop);provenance.append({'station':name,'arrival_cell':t['refs'][aidx],'departure_cell':t['refs'][didx],'raw_arrival':t['raw'][aidx],'raw_departure':t['raw'][didx]})
   if spec['complete_only'] and unknown:rejected.append({**info,'reason':'outside positive complete-clock selection','unknown':unknown});continue
   if not unknown:
    diffs=[(sec(b)-sec(a))%86400 for a,b in zip(clocks,clocks[1:])]
    if sum(diffs)>86400:rejected.append({**info,'reason':'strict selection excludes over-one-cycle chronology ambiguity; original retained'});continue
   train={'checi':[rawtrain['number'],'',''],'timetable':stops,'shown':True,'passenger':1,'autoItem':True,'UI':{}}
   for target,sourcekey in [('sfz','origin'),('zdz','destination'),('type','type')]:
    if rawtrain[sourcekey]['value']:train[target]=rawtrain[sourcekey]['value']
   selected.append({'train':train,'source':{'sheet':block['sheet'],'header':block['header'],'header_cell':rawtrain['header_cell'],'direction':block['direction'],'direction_evidence':block['direction_evidence'],'origin':rawtrain['origin'],'destination':rawtrain['destination'],'type':rawtrain['type'],'stops':provenance,'unknown':unknown}})
 assert selected
 # Native Railway/Train/Diagram fields follow the frozen sample and current accepted format.
 line={'name':line_name,'start_milestone':spec['stations'][0][1],'stations':[{'zhanming':n,'licheng':km,'dengji':4,'direction':3,'show':True,'passenger':True,'freight':True,'prevSingle':False,'tracks':[]} for n,km in spec['stations']],'rulers':[],'forbid':{'different':True,'downShow':False,'upShow':False,'nodes':[]},'forbid2':{'different':True,'downShow':False,'upShow':False,'nodes':[]},'notes':{'author':'工作簿历史测试节选','version':'20261118','note':spec['mileage_basis']}}
 config={'start_hour':0,'end_hour':24,'seconds_per_pix':120,'pixels_per_km':3,'show_time_mark':0,'time_font':'PingFang SC,8,-1,5,50,0,0,0,0,0','rail_font':'PingFang SC,10,-1,5,50,0,0,0,0,0','train_font':'PingFang SC,10,-1,5,50,0,0,0,0,0','avoid_cover':True,'step_label_height':15}
 document={'line':line,'trains':[v['train'] for v in selected],'circuits':[],'paths':[],'filters':[],'config':config,'pages':[{'name':'24小时全景','note':spec['scope'],'railways':[line_name]}],'markdown':'历史铁路时刻数据，仅作软件测试，不用于行车或出行。\n'+spec['scope']+'\n里程：'+spec['mileage_basis']}
 filename='测试运行图'+spec['id']+'_'+spec['name']+'.pyetgr';write(out/filename,document)
 srcfile=out/(filename+'.sources.json');write(srcfile,{'workbook_sha256':expected,'fetched':datetime.datetime.now().astimezone().isoformat(),'specification':spec,'records':[v['source'] for v in selected],'excluded_records':rejected,'unknown_fields':sum(len(v['source']['unknown']) for v in selected),'raw_all_cells_archive':'Docs/Evidence/ReleaseDistribution/20261118/workbook-cells-current.json','scope_statement':'geographic/time-cell excerpt; raw rows outside chosen stations remain in all-blocks-extracted.json; no invented clock or endpoint'})
 item={'id':spec['id'],'file':filename,'path':str((out/filename).resolve()),'sha256':hashlib.sha256((out/filename).read_bytes()).hexdigest(),'line':line_name,'stations':len(spec['stations']),'trains':len(selected),'complete_trains':sum(not v['source']['unknown'] for v in selected),'unknown_fields':sum(len(v['source']['unknown']) for v in selected),'up':sum(v['source']['direction']=='up' for v in selected),'down':sum(v['source']['direction']=='down' for v in selected),'mileage':'REAL Wikipedia-derived; no synthetic spacing','scope':spec['scope'],'sheets':sorted(set(v['source']['sheet'] for v in selected),key=int),'source_sidecar':srcfile.name}
 summary.append(item)
write(e/'testdata-summary.json',summary)
assert hashlib.sha256(src.read_bytes()).hexdigest()==expected
print(json.dumps(summary,ensure_ascii=False,indent=2))
