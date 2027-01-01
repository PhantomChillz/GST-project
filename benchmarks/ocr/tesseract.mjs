import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { createWorker, PSM } from 'tesseract.js';

const directory = process.argv[2];
const samples = JSON.parse(await readFile(resolve(directory, 'manifest.json')));
const worker = await createWorker('eng', 1, {
  langPath: resolve('node_modules/@tesseract.js-data/eng/4.0.0_best_int'),
  cachePath: directory,
});
try {
  for (const sample of samples) {
    const start = performance.now();
    const passes = [];
    for (const mode of [PSM.AUTO, PSM.SPARSE_TEXT]) {
      await worker.setParameters({ tessedit_pageseg_mode: mode });
      const result = await worker.recognize(resolve(directory, sample.image));
      passes.push(result.data.text);
    }
    console.log(JSON.stringify({id: sample.id, text: passes.join('\f'), milliseconds: performance.now() - start}));
  }
} finally {
  await worker.terminate();
}
