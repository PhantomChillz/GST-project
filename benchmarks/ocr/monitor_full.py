"""Update the report until each of the three engines has scored every dataset."""
import json
import pathlib
import subprocess
import sys
import time

root=pathlib.Path(sys.argv[1])
output=pathlib.Path(sys.argv[2])
script=pathlib.Path(__file__).with_name('report_full.py')
while True:
    subprocess.run([sys.executable,str(script),str(root),str(output)],check=True)
    result=json.loads(output.read_text())
    if all(e['complete'] for d in result['datasets'].values() for e in d['engines'].values()):
        subprocess.run([sys.executable,str(script.with_name('final_report.py')),str(output),str(output.with_name('gst-ocr-full-report.md'))],check=True)
        print('All dataset and model combinations have completed.',flush=True)
        break
    time.sleep(45)
