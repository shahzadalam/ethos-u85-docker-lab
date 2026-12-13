from pathlib import Path
import csv,sys,shutil,json,hashlib
from datetime import datetime
from pathlib import Path
root=Path(sys.argv[1]).resolve()
out=root/'reports'
graph='34bb3b2a2b47f63d4ae6fe087a3aa3d10bc4e2db0d0b9bf01508acd2b15c22a7'
def check(x,msg):
 if not x:raise ValueError(msg)
rows=[]
for n in (128,256,512):
 for kind in ['compatibility','performance']:
  d=json.loads((out/f'{n}-{kind}.json').read_text());res=d['results'][0]
  b=d['backends'][0]; cfg=b['configuration']
  check(d['model']['hash']==graph and d['tool']['version']=='0.14.2' and res['status']=='ok' and b['version']=='4.4.1', 'Graph, compiler, tool or status changed')
  check(cfg['system_config']=='Ethos_U85_SYS_DRAM_Mid' and cfg['memory_mode']=='Dedicated_Sram_384KB' and cfg['accelerator_config']==f'ethos-u85-{n}' and cfg['optimization_strategy']=='Performance', 'Bad profile')
  metrics={r['name']:r.get('value') for r in res['metrics']}
  if kind=='compatibility':check(metrics['accelerator_operator_percentage']==100 and len(res['entities'])==100,'Unexpected compatibility')
 job=root/f'check-{n}-performance'
 for typ,pat in [('summary','*summary*.csv'),('layers','*per-layer.csv')]:
  [src]=job.rglob(pat)
  shutil.copyfile(src,out/f'{n}-{typ}.csv')
 with (out/f'{n}-summary.csv').open() as f:[s]=csv.DictReader(f)
 check(float(s['core_clock'])==1e9 and float(s['arena_cache_size'])==384 and float(s['nn_macs'])==300987520 and int(s['batch_size'])==1,'Bad clock or memory')
 check(int(s['cycles_total'])==metrics['total_cycles']=={128:11172527,256:6814196,512:3916855}[n] and abs(metrics['batch_inference_time']*1e6-metrics['total_cycles'])<0.01,'Review changed estimates before using these lab notes')
 with (out/f'{n}-layers.csv').open() as f:layers=list(csv.DictReader(f))
 check(len(layers)==100,'Check operator mapping')
 cols=['Op Cycles','NPU','DRAM AC','SRAM AC','Staging Usage','MAC Count']
 row=dict(mac=n,engine='mlia',vela='4.4.1',clock_hz=1000000000)
 row.update({k:float(s[k]) for k in ['cycles_total','cycles_npu','cycles_sram_access','cycles_dram_access','sram_memory_used','dram_memory_used','sram_total_bytes','dram_total_bytes','inferences_per_second','nn_macs','total_npu_encoded_weights','sram_feature_map_read_bytes','sram_feature_map_write_bytes','sram_weight_read_bytes','dram_feature_map_read_bytes','dram_feature_map_write_bytes','dram_weight_read_bytes']})
 row['layers']=[[x['Original Operator']]+[int(float(x[k])) for k in cols] for x in layers]
 rows.append(row)
with (out/'summary.csv').open('w',newline='') as f:
 w=csv.DictWriter(f,fieldnames=[k for k in rows[0] if k!='layers']+['estimate_ms'],extrasaction='ignore')
 w.writeheader()
 for r in rows:w.writerow(dict(r,estimate_ms=r['cycles_total']/1e6))
print("Verified graph, clock, memory profile and compatibility. Results in",out)
