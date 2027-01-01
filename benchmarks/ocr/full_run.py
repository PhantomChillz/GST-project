"""Resumable full benchmark orchestrator. Run each OCR engine on every image."""
import argparse
import concurrent.futures
import json
import os
import pathlib
import subprocess
import sys
import time

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('root', type=pathlib.Path)
    parser.add_argument('--engine', choices=['vision','paddle','tesseract'], required=True)
    parser.add_argument('--workers', type=int, default=2)
    parser.add_argument('--paddle-python', default='/tmp/gst-paddle-bench/bin/python')
    parser.add_argument('--paddle-threads', type=int, default=1)
    args = parser.parse_args()
    work = pathlib.Path(__file__).resolve().parent
    dart = '/opt/homebrew/share/flutter/bin/cache/dart-sdk/bin/dart'
    # Smaller datasets start while the large collection is still downloading.
    for config, count in [('regional',40), ('injection',24), ('default',130), ('grocery',169), ('synthetic',2000)]:
        directory = args.root / config
        while not (directory/'manifest.json').exists():
            print(config, 'waiting for download', flush=True)
            time.sleep(10)
        manifest = json.loads((directory/'manifest.json').read_text())
        if len(manifest) != count:
            raise RuntimeError(f'{config}: expected {count}, got {len(manifest)}')
        output = directory / (args.engine + '.jsonl')
        if output.exists() and sum(1 for _ in output.open()) == count:
            print(args.engine, config, 'already complete', count, flush=True)
            continue
        shard_root=directory / (args.engine+'-shards')
        shard_root.mkdir(exist_ok=True)
        def run_shard(index):
            shard=shard_root / str(index)
            shard.mkdir(exist_ok=True)
            entries=manifest[index::args.workers]
            expected={r['id'] for r in entries}
            result_file=shard/'result.jsonl'
            seen=set()
            if result_file.exists():
                for line in result_file.read_text().splitlines():
                    try:
                        seen.add(json.loads(line)['id'])
                    except json.JSONDecodeError:
                        raise RuntimeError(f'Invalid checkpoint {result_file}')
            pending=[row for row in entries if row['id'] not in seen]
            if not pending:
                return result_file
            for row in pending:
                image=shard/row['image']
                if not image.exists():
                    image.symlink_to((directory/row['image']).resolve())
            (shard/'manifest.json').write_text(json.dumps(pending,ensure_ascii=False))
            if args.engine=='vision':
                cmd=['swift',str(work/'vision.swift'),str(shard)]
            elif args.engine=='tesseract':
                cmd=['node',str(work/'tesseract.mjs'),str(shard)]
            else:
                cmd=[args.paddle_python,str(work/'paddle.py'),str(shard)]
            env={**os.environ,'GST_OCR_THREADS':str(args.paddle_threads)} if args.engine=='paddle' else os.environ
            with result_file.open('a') as out, (shard/'stderr.log').open('a') as error:
                subprocess.run(cmd,stdout=out,stderr=error,check=True,env=env)
            rows=[json.loads(line) for line in result_file.read_text().splitlines()]
            if len(rows)!=len(expected) or {r['id'] for r in rows}!=expected:
                raise RuntimeError(f'Incomplete or duplicate results in {result_file}')
            return result_file
        print(args.engine, config, 'starting', count, flush=True)
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
            files=list(pool.map(run_shard,range(args.workers)))
        with output.open('w') as out:
            for file in files:
                out.write(file.read_text())
        print(args.engine, config, 'complete', count, flush=True)
        subprocess.run([dart,str(work/'score_full.dart'),str(directory),str(output)],check=True)
if __name__=='__main__':
    main()
