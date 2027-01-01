"""Create a human-readable report from the full benchmark's completed scores."""
import json
import pathlib
import sys

source=pathlib.Path(sys.argv[1])
destination=pathlib.Path(sys.argv[2])
result=json.loads(source.read_text())
if not all(e['complete'] for d in result['datasets'].values() for e in d['engines'].values()):
    raise SystemExit('The full benchmark is still running.')
lines=['# Full GST OCR benchmark','',
       f"Completed at {result['updated_at']}. Each engine processed every source image.",'',
       '| Dataset | Model | Images | Valid seller labels | Seller detected | Wrong sole GSTIN | Valid GSTIN detected |',
       '|---|---|---:|---:|---:|---:|---:|']
for dataset,data in result['datasets'].items():
    for engine,details in data['engines'].items():
        m=details['metrics']['groups']['all']
        n=m['valid_seller_labels']
        accuracy=f"{m['seller_detected']} ({m['seller_detected']/n:.1%})" if n else '—'
        lines.append(f"| {dataset} | {engine} | {m['images']} | {n} | {accuracy} | {m['wrong_automatic_candidate']} | {m['any_valid_gstin']} |")
lines.extend(['','## Held-out synthetic invoices','',
              '| Model | Test rows | Seller detected | Wrong sole GSTIN |','|---|---:|---:|---:|'])
for engine,details in result['datasets']['synthetic']['engines'].items():
    m=details['metrics']['groups']['split:test']
    n=m['valid_seller_labels']
    lines.append(f"| {engine} | {m['images']} | {m['seller_detected']} ({m['seller_detected']/n:.1%}) | {m['wrong_automatic_candidate']} |")
lines.extend(['','## Interpretation','',
              'The synthetic collection has exact generated labels. The grocery collection has 169 real photos but only the manually reviewed subset has ground-truth GSTINs. Valid-GSTIN recognition coverage is reported for all real photos and is distinct from seller accuracy. Some photos are continuation pages or rotated. The Hindi issuer labels cover several document types, including utility bills and payment advice.',
              '', 'The full benchmark uses desktop OCR configurations and the app production GSTIN parser. Mobile ML Kit and device timings remain separate. No generated GSTINs were queried using the live provider.'])
destination.write_text('\n'.join(lines)+'\n')
