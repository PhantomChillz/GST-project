"""Fetch all published invoice/receipt rows and maintain exact dataset labels."""
import concurrent.futures
import json
import pathlib
import re
import sys
import time
import urllib.parse
import urllib.request

ROOT = pathlib.Path(sys.argv[1])
SERV = 'https://datasets-server.huggingface.co/rows'
DIVYA = 'Divya52/indian-gst-invoices'
HINDI = 'hyperbots-inc/synthetic-hindi-business-documents'
CONFIGS = [(DIVYA, 'synthetic', 'train', 2000), (DIVYA, 'regional', 'train', 40),
           (DIVYA, 'injection', 'train', 24), (HINDI, 'default', 'test', 130)]

def fetch(url):
    for attempt in range(5):
        try:
            with urllib.request.urlopen(url, timeout=90) as response:
                return response.read()
        except Exception:
            if attempt == 4:
                raise
            time.sleep(2 ** attempt)

def rows(dataset, config, split, offset, length):
    url = SERV + '?' + urllib.parse.urlencode(dict(dataset=dataset, config=config,
                                                   split=split, offset=offset, length=length))
    return json.loads(fetch(url))['rows']

def prepare(row, dataset, config):
    label = json.loads(row['label'] if dataset == DIVYA else row['labels'])
    if dataset == DIVYA:
        seller = label['supplier'].get('gstin')
        buyer = label['buyer'].get('gstin')
        condition, layout = row['level'], row['layout']
    else:
        fields = {field['key']:field.get('value_normalized') for field in row['fields']}
        seller = label.get('seller_gstin') or fields.get('issuer_gstin') or fields.get('seller_gstin')
        buyer = label.get('bill_to_gstin') or fields.get('buyer_gstin') or fields.get('bill_to_gstin')
        condition, layout = row['copy_condition'], row['doc_type']
    directory = ROOT / config
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / (row['id'] + '.img')
    if not path.exists() or path.stat().st_size == 0:
        path.write_bytes(fetch(row['image']['src']))
    return dict(id=row['id'], image=path.name, source=dataset, layout=layout,
                level=condition, expected=seller, buyer=buyer,
                split=row.get('split', 'test'), label=label)

def run_config(spec):
    dataset, config, split, total = spec
    directory = ROOT / config
    directory.mkdir(parents=True, exist_ok=True)
    manifest = directory / 'manifest.json'
    if manifest.exists():
        result = json.loads(manifest.read_text())
        if len(result) == total and all((directory / r['image']).exists() for r in result):
            print(config, 'already complete', total, flush=True)
            return
    results = []
    # Fetch batches sequentially while downloading the associated images concurrently.
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
        for offset in range(0, total, 100):
            batch = rows(dataset, config, split, offset, min(100, total-offset))
            results.extend(pool.map(lambda entry: prepare(entry['row'], dataset, config), batch))
            print(config, len(results), '/', total, flush=True)
    assert len(results) == total and len({r['id'] for r in results}) == total
    manifest.write_text(json.dumps(results, ensure_ascii=False, indent=2))
    print(config, 'complete', len(results), flush=True)

if __name__ == '__main__':
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(run_config, CONFIGS))
