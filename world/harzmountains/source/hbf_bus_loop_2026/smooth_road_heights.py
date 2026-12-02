from pathlib import Path
import json,re,numpy as np
ROOT=Path('world/harzmountains');OUT=ROOT/'source/hbf_bus_loop_2026';by={int(r['num']):r for r in json.loads((ROOT/'jsondata/roads.json').read_text())};changed={257,258,259,276,333};removed=set();maxlift=0.
for n in changed:
 ps=by[n]['points'];old=[q['pos'][1] for q in ps];ends=[ps[0]['pos'].copy(),ps[-1]['pos'].copy()]
 for _ in range(len(ps)):
  for inds,offset in [(range(1,len(ps)),-1),(range(len(ps)-2,-1,-1),1)]:
   for i in inds:
    j=i+offset;dist=float(np.linalg.norm(np.array(ps[i]['pos'])[::2]-np.array(ps[j]['pos'])[::2]));ps[i]['pos'][1]=max(ps[i]['pos'][1],ps[j]['pos'][1]-.04*dist)
 for q in ps:q['pos'][1]=round(q['pos'][1],2)
 assert ps[0]['pos']==ends[0] and ps[-1]['pos']==ends[1]
 maxlift=max(maxlift,max(q['pos'][1]-y for q,y in zip(ps,old)))
assert maxlift<.3,maxlift
source=(ROOT/'source/wernigerode_rework_2026/apply_layout.py').read_text();exec(source[source.index('# Scene reference curves:'):source.index('# Remove obstructing residence')]);scene=scene.replace('material = ExtResource("7_j2dcm")\n','').replace('color = Color(1, 0.54901963, 0, 1)\n','')
s=json.dumps(sorted(by.values(),key=lambda r:r['num']),ensure_ascii=False,indent='\t');s=re.sub(r'\[\s+([-\d.eE+,\s]+)\]',lambda m:'['+', '.join(v.strip() for v in m[1].split(','))+']',s);(ROOT/'jsondata/roads.json').write_text(s+'\n');(ROOT/'mapscenes/editorobjects_harzmountains.tscn').write_text(scene)
r=json.loads((OUT/'applied.json').read_text());r['max_grade']=round(max(abs(b['pos'][1]-a['pos'][1])/float(np.linalg.norm(np.array(a['pos'])[::2]-np.array(b['pos'])[::2])) for n in changed for a,b in zip(by[n]['points'],by[n]['points'][1:])),3);r['road_height_smoothing_max_lift']=round(maxlift,2);(OUT/'applied.json').write_text(json.dumps(r,indent=2)+'\n');print('Smoothed station-road grades:',r['max_grade'],'max extra road height:',round(maxlift,2))
