"""Benchmark PP-OCRv6 small through RapidOCR's ONNX runtime."""
import json
import os
import pathlib
import sys
import time
from PIL import Image
import numpy as np
from rapidocr import RapidOCR, OCRVersion, ModelType

directory = pathlib.Path(sys.argv[1])
engine = RapidOCR(params={
    'Det.ocr_version': OCRVersion.PPOCRV6,
    'Det.model_type': ModelType.SMALL,
    'Rec.ocr_version': OCRVersion.PPOCRV6,
    'Rec.model_type': ModelType.SMALL,
    'Rec.lang_type': 'en',
    **({'EngineConfig.onnxruntime.intra_op_num_threads': int(os.environ['GST_OCR_THREADS']),
        'EngineConfig.onnxruntime.inter_op_num_threads': 1} if 'GST_OCR_THREADS' in os.environ else {}),
})
for sample in json.loads((directory / 'manifest.json').read_text()):
    start = time.perf_counter()
    with Image.open(directory / sample['image']) as image:
        pixels = np.array(image.convert('RGB'))[:, :, ::-1].copy()
    result = engine(pixels)
    print(json.dumps({
        'id': sample['id'], 'text': '\n'.join(result.txts or []),
        'milliseconds': (time.perf_counter() - start) * 1000,
    }), flush=True)
