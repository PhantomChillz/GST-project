"""Download the five publicly licensed, manually labeled pilot photos."""
import json
import pathlib
import sys
import urllib.parse
import urllib.request

output = pathlib.Path(sys.argv[1])
output.mkdir(parents=True, exist_ok=True)
manifest_path = pathlib.Path(__file__).with_name('real-grocery-manifest.json')
manifest = json.loads(manifest_path.read_text())
for row in manifest:
    name = 'Photos/Photos/' + row['image']
    url = ('https://www.kaggle.com/api/v1/datasets/download/' + row['source']
           + '/' + urllib.parse.quote(name, safe=''))
    with urllib.request.urlopen(url, timeout=90) as response:
        (output / row['image']).write_bytes(response.read())
(output / 'manifest.json').write_text(json.dumps(manifest, indent=2))
