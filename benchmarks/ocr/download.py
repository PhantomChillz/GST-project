"""Download a reproducible held-out subset of CC BY 4.0 GST invoices."""
import argparse
import concurrent.futures
import json
import pathlib
import urllib.parse
import urllib.request

DATASET = 'Divya52/indian-gst-invoices'
BASE = 'https://datasets-server.huggingface.co/rows'

def read_rows(offset):
    query = urllib.parse.urlencode(dict(dataset=DATASET, config='synthetic',
                                       split='train', offset=offset, length=100))
    with urllib.request.urlopen(BASE + '?' + query, timeout=90) as response:
        return json.load(response)['rows']

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=pathlib.Path, required=True)
    parser.add_argument('--per-group', type=int, default=4)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    groups = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        batches = pool.map(read_rows, range(0, 2000, 100))
        for batch in batches:
            for entry in batch:
                row = entry['row']
                if row['split'] != 'test':
                    continue
                label = json.loads(row['label'])
                supplier = label['supplier'].get('gstin')
                if not supplier:
                    continue
                group = (row['layout'], row['level'])
                selected = groups.setdefault(group, [])
                if len(selected) < args.per_group:
                    selected.append(row)
            if len(groups) == 12 and all(len(rows) >= args.per_group for rows in groups.values()):
                break
    rows = [row for key in sorted(groups) for row in groups[key]]
    def download(row):
        label = json.loads(row['label'])
        path = args.output / (row['id'] + '.img')
        with urllib.request.urlopen(row['image']['src'], timeout=90) as response:
            path.write_bytes(response.read())
        return dict(id=row['id'], image=path.name, layout=row['layout'], level=row['level'],
                    expected=label['supplier']['gstin'], buyer=label['buyer'].get('gstin'),
                    source=DATASET, label=label)
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        manifest = list(pool.map(download, rows))
    (args.output / 'manifest.json').write_text(json.dumps(manifest, indent=2))
    print('Downloaded', len(manifest), 'held-out images.')
    print({str(key):len(value) for key,value in sorted(groups.items())})

if __name__ == '__main__':
    main()
