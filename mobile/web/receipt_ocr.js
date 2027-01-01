(() => {
  let workerPromise;
  let queue = Promise.resolve();

  function getWorker() {
    workerPromise ??= Tesseract.createWorker('eng', 1, {
      workerPath: '/ocr/main/worker.min.js',
      corePath: '/ocr/core',
      langPath: '/ocr/lang',
      workerBlobURL: false,
    }).catch(error => {
      workerPromise = undefined;
      throw error;
    });
    return workerPromise;
  }

  function draw(source, angle = 0, enhance = false) {
    const inputWidth = source.videoWidth ?? source.width;
    const inputHeight = source.videoHeight ?? source.height;
    const scale = Math.min(2, 2400 / Math.max(inputWidth, inputHeight));
    const width = Math.round(inputWidth * scale);
    const height = Math.round(inputHeight * scale);
    const quarterTurn = Math.abs(angle) === 90;
    const canvas = document.createElement('canvas');
    canvas.width = quarterTurn ? height : width;
    canvas.height = quarterTurn ? width : height;
    const context = canvas.getContext('2d');
    context.fillStyle = '#fff';
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.translate(canvas.width / 2, canvas.height / 2);
    context.rotate(angle * Math.PI / 180);
    if (enhance) context.filter = 'grayscale(1) contrast(1.7)';
    context.drawImage(source, -width / 2, -height / 2, width, height);
    return canvas;
  }

  function enqueue(run) {
    const job = queue.then(run);
    queue = job.catch(() => {});
    return job;
  }

  async function scan(worker, frame, mode) {
    await worker.setParameters({ tessedit_pageseg_mode: mode });
    return (await worker.recognize(frame)).data.text;
  }

  window.gstRecognizeVideo = video => {
    const frame = draw(video);
    return enqueue(async () => scan(await getWorker(), frame, Tesseract.PSM.SPARSE_TEXT));
  };

  window.gstRecognizePhoto = async (bytes, mime, isReadable) => {
    const source = await createImageBitmap(new Blob([bytes], { type: mime }));
    try {
      return await enqueue(async () => {
        const worker = await getWorker();
        const frame = draw(source);
        const primary = await scan(worker, frame, Tesseract.PSM.AUTO);
        const sparse = await scan(worker, frame, Tesseract.PSM.SPARSE_TEXT);
        const original = [primary, sparse].join('\f');
        if (isReadable(original)) return original;

        for (const angle of [0, 90, -90, 180]) {
          const text = await scan(worker, draw(source, angle, true), Tesseract.PSM.AUTO);
          if (isReadable(text)) return text;
        }
        return original;
      });
    } finally {
      source.close();
    }
  };
})();
