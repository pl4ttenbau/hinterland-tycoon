"""Compact Hbf bus circulation and direct eastern approach. Single use."""
from pathlib import Path
import copy,json,re,zipfile,hashlib,math
import numpy as np
ROOT=Path(__file__).resolve().parents[2];OUT=Path(__file__).parent
assert not (OUT/'applied.json').exists(),'Already applied'
files=['jsondata/roads.json','mapscenes/editorobjects_harzmountains.tscn'];before={f:(ROOT/f).read_bytes() for f in files}
original=json.loads(before[files[0]]);by={int(r['num']):copy.deepcopy(r) for r in original};assert len(by)==321 and max(by)==332
preserve=[ROOT/'mapscenes/world_harzmountains.tscn',ROOT/'jsondata/tracks.json',ROOT/'jsondata/interchanges.json',*ROOT.glob('heightdata/*.res'),*ROOT.glob('vegetation/*')];hashes={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in preserve if p.is_file()}
height={z:np.fromfile('/tmp/hbf_bus_12_%02d.rf'%z,np.float32).reshape(256,256) for z in [4,5]}
def h(x,z):
 ix,iz=int(x),int(z);fx,fz=x-ix,z-iz
 def at(x,z):return float(height[z//256][z%256,x-3072])
 return (at(ix,iz)*(1-fx)+at(ix+1,iz)*fx)*(1-fz)+(at(ix,iz+1)*(1-fx)+at(ix+1,iz+1)*fx)*fz

def pos(x,z):return [float(x),round(h(x,z)+.2,2),float(z)]
W=copy.deepcopy(by[258]['points'][-1]['pos']);E=pos(3218,1189);S=pos(3185,1204);L=copy.deepcopy(by[276]['points'][-1]['pos'])
# Freeze the existing native smoothed Schmatzfelder curve before an exact control-point split.
old= json.loads(Path('/tmp/hbf_bus_142.json').read_text());split=3;J=copy.deepcopy(old['points'][split]['pos'])
by[142]=copy.deepcopy(old);by[142]['points']=copy.deepcopy(old['points'][:split+1]);by[334]=copy.deepcopy(old);by[334]['num']=334;by[334]['name']='Wernigerode Schmatzfelder Straße Bahnhofsknoten Nord';by[334]['points']=copy.deepcopy(old['points'][split:])
changed={142,257,258,259,276,333,334};removed=set()

def curve(n,name,controls):
 a=np.array(controls,float);samples=[]
 for i in range(len(a)-1):
  p,q=a[i:i+2];m=(q-a[max(0,i-1)])*.45;k=(a[min(len(a)-1,i+2)]-p)*.45
  for t in np.linspace(0,1,max(2,int(np.linalg.norm(q[::2]-p[::2])/2)+1))[:-1]:
   samples.append((2*t**3-3*t*t+1)*p+(t**3-2*t*t+t)*m+(-2*t**3+3*t*t)*q+(t**3-t*t)*k)
 samples.append(a[-1]);ps=[{'pos':pos(round(float(v[0]),2),round(float(v[2]),2))} for v in samples]
 for end,target in [(0,a[0]),(-1,a[-1])]:
  delta=float(target[1])-ps[end]['pos'][1]
  for p in ps:
   d=np.linalg.norm(np.array(p['pos'])[::2]-target[::2]);p['pos'][1]=round(p['pos'][1]+delta*max(0,1-d/8),2)
  ps[end]['pos']=list(target)
 by[n]={'num':n,'name':name,'type':'cobblestone_road','autosmooth':False,'points':ps}
curve(258,'Wernigerode Busbahnhof Nordseite',[W,pos(3163,1179),pos(3180,1175),pos(3204,1175),pos(3214,1179),E])
curve(259,'Wernigerode Busbahnhof Südwestseite',[W,pos(3163,1200),pos(3180,1204),S])
curve(333,'Wernigerode Busbahnhof Südostseite',[S,pos(3204,1204),pos(3214,1200),E])
curve(257,'Wernigerode Busbahnhof direkte Ostzufahrt',[E,pos(3245,1189.2),pos(3271,1189.5),J])
curve(276,'Wernigerode Busbahnhof Stadtzufahrt',[S,pos(3187,1218),pos(3193,1233),L])
# Rebuild the touched endpoint links, including the old eastern junction losing its station arm.
groups={}
for n,r in by.items():
 for i in [0,len(r['points'])-1]:groups.setdefault(tuple(r['points'][i]['pos']),[]).append(n)
touched={tuple(by[n]['points'][i]['pos']) for n in changed for i in [0,-1]};affected=set(changed)
for n,r in by.items():
 for i,p in enumerate(r['points']):
  links=p.get('cross',{}).get('autoConnectiveRoads',[])+p.get('cross',{}).get('connectiveRoads',[])
  if n in affected or tuple(p['pos']) in touched or any(m in affected for m in links):
   oldp=copy.deepcopy(p);p.pop('cross',None)
   if i in [0,len(r['points'])-1]:
    links=sorted(m for m in groups[tuple(p['pos'])] if m!=n)
    if links:p['cross']={'autoConnectiveRoads':links}
   if p!=oldp:changed.add(n)
for n in changed:
 for i,p in enumerate(by[n]['points']):
  if 'cross' in p:assert i in [0,len(by[n]['points'])-1]
  for m in p.get('cross',{}).get('autoConnectiveRoads',[]):
   matches=[q for q in [by[m]['points'][0],by[m]['points'][-1]] if q['pos']==p['pos']];assert matches and n in matches[0]['cross']['autoConnectiveRoads'],(n,m)
# Sample native rail Beziers: no accidental new level crossings or encroachment.
rail=[]
for track in json.loads((ROOT/'jsondata/tracks.json').read_text()):
 for p,q in zip(track['points'],track['points'][1:]):
  a=np.array(p['pos']);b=np.array(q['pos']);ho=np.array(p.get('handleOut',[-v for v in p.get('handleIn',[0,0,0])]));hi=np.array(q.get('handleIn',[0,0,0]))
  if min(a[0],b[0])>3350 or max(a[0],b[0])<3100 or min(a[2],b[2])>1260 or max(a[2],b[2])<1100:continue
  ps=[(1-t)**3*a+3*(1-t)**2*t*(a+ho)+3*(1-t)*t*t*(b+hi)+t**3*b for t in np.linspace(0,1,25)];rail.extend(zip(ps,ps[1:]))
ra=np.array([a[::2] for a,b in rail]);rv=np.array([(b-a)[::2] for a,b in rail]);den=np.maximum(np.sum(rv*rv,axis=1),1e-8)
clearance=999.;newroads=[257,258,259,276,333]
for n in newroads:
 for p in by[n]['points']:
  d=np.array(p['pos'])[::2]-ra;t=np.clip(np.sum(d*rv,axis=1)/den,0,1);clearance=min(clearance,float(np.min(np.linalg.norm(d-rv*t[:,None],axis=1))))
assert clearance>10,clearance
max_grade=max(abs(q['pos'][1]-p['pos'][1])/np.linalg.norm(np.array(q['pos'])[::2]-np.array(p['pos'])[::2]) for n in newroads for p,q in zip(by[n]['points'],by[n]['points'][1:]));assert max_grade<.13,max_grade
# Bus stops using these roads would need explicit anchor remapping; none currently exist.
for interchange in json.loads((ROOT/'jsondata/interchanges.json').read_text()):
 for stop in interchange.get('stops',[]):assert not (stop.get('domain')=='ROAD' and stop.get('roadNum',stop.get('trackNum')) in affected)
with zipfile.ZipFile(OUT/'before.zip','w',zipfile.ZIP_DEFLATED) as z:
 for f,data in before.items():z.writestr(f,data)
source=(OUT.parent/'wernigerode_rework_2026/apply_layout.py').read_text();exec(source[source.index('# Scene reference curves:'):source.index('# Remove obstructing residence')]);scene=scene.replace('material = ExtResource("7_j2dcm")\n','').replace('color = Color(1, 0.54901963, 0, 1)\n','')
for f,data in before.items():assert (ROOT/f).read_bytes()==data
s=json.dumps(sorted(by.values(),key=lambda r:r['num']),ensure_ascii=False,indent='\t');s=re.sub(r'\[\s+([-\d.eE+,\s]+)\]',lambda m:'['+', '.join(v.strip() for v in m[1].split(','))+']',s)
(ROOT/'jsondata/roads.json').write_text(s+'\n');(ROOT/'mapscenes/editorobjects_harzmountains.tscn').write_text(scene)
assert hashes=={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in preserve if p.is_file()}
assert all(r==by[int(r['num'])] for r in original if int(r['num']) not in changed)
def length(r):return sum(float(np.linalg.norm(np.array(p['pos'])-np.array(q['pos']))) for p,q in zip(r['points'],r['points'][1:]))
ob={int(r['num']):r for r in original}
report={'changed':sorted(changed),'added':[333,334],'count':len(by),'loop_bounds_xz':[3157,3218,1175,1204],'east_junction':J,'city_junction':S,'shortest_station_to_east_old':round(min(length(ob[258]),length(ob[259]))+length(ob[257]),1),'shortest_station_to_east_new':round(min(length(by[258]),length(by[259])+length(by[333]))+length(by[257]),1),'rail_clearance':round(clearance,2),'max_grade':round(float(max_grade),3),'terrain_paint_buildings_rails_and_stops_unchanged':True}
(OUT/'applied.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report))
