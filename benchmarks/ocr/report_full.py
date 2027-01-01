"""Publish current full-run progress and completed aggregate metrics."""
import json
import pathlib
import sys
from datetime import datetime, timezone

root=pathlib.Path(sys.argv[1])
out=pathlib.Path(sys.argv[2])
configs={'synthetic':2000,'regional':40,'injection':24,'default':130,'grocery':169}
engines=['vision','paddle','tesseract']
report={'updated_at':datetime.now(timezone.utc).isoformat(),'datasets':{}}
for name,total in configs.items():
    path=root/name
    result={'planned_images':total,'downloaded_images':sum(1 for p in path.iterdir() if p.suffix.lower() in ('.img','.jpg','.jpeg','.png')) if path.exists() else 0,'engines':{}}
    for engine in engines:
        score=path/(engine+'-score.json')
        shards=list((path/(engine+'-shards')).glob('*/result.jsonl'))
        processed=sum(sum(1 for line in shard.open() if line.strip()) for shard in shards)
        metrics=json.loads(score.read_text()) if score.exists() else None
        result['engines'][engine]={'processed':processed,'complete':metrics is not None,'metrics':metrics}
    report['datasets'][name]=result
temp=out.with_suffix('.tmp')
temp.write_text(json.dumps(report,indent=2))
temp.replace(out)
for name,data in report['datasets'].items():
 print(name,data['downloaded_images'],'/',data['planned_images'],[(engine, data['engines'][engine]['processed']) for engine in engines])
