# GST OCR pilot benchmark

Run from the GST workspace root. The source images and raw OCR outputs are held in a temporary directory and are not bundled in the mobile application.

## Datasets

- Divya52 / [Indian GST invoices](https://huggingface.co/datasets/Divya52/indian-gst-invoices), CC BY 4.0. The pilot selects four held-out samples per combination of four layouts and three conditions (48 images). Fixed per-document test membership comes from its `split` column. The file `synthetic-pilot-manifest.json` records the sampled IDs.
- Surajit Sadhukhan / [Indian Grocery Tax Invoice Image Dataset](https://www.kaggle.com/datasets/surajitsadhukhan/indian-grocery-tax-invoice-image-dataset), CC BY 4.0. Five source photos (three distinct suppliers) have manually checked GSTIN labels in `real-grocery-manifest.json`. The source catalog has 169 photos, with document-level metadata; remaining photos require human annotation for GSTIN accuracy.
- [Hyperbots synthetic Hindi business documents](https://huggingface.co/datasets/hyperbots-inc/synthetic-hindi-business-documents), CC BY 4.0. Useful for Hindi/bilingual pages, carbon copies and negative cases. Not included in this pilot.

## Reproduce

```sh
python3 benchmarks/ocr/download.py --output /tmp/gst-ocr-benchmark --per-group 4
python3 benchmarks/ocr/download_real.py /tmp/gst-real-benchmark
swift benchmarks/ocr/vision.swift /tmp/gst-ocr-benchmark > /tmp/gst-ocr-benchmark/vision.jsonl
node benchmarks/ocr/tesseract.mjs /tmp/gst-ocr-benchmark > /tmp/gst-ocr-benchmark/tesseract.jsonl
```

In an isolated Python 3.10 environment, install `rapidocr==3.10.1` and `onnxruntime==1.23.2`. To run PP-OCRv6 small:

```sh
python benchmarks/ocr/paddle.py /tmp/gst-ocr-benchmark > /tmp/gst-ocr-benchmark/paddle.jsonl
dart benchmarks/ocr/score.dart /tmp/gst-ocr-benchmark /tmp/gst-ocr-benchmark/paddle.jsonl
```

Repeat each engine and scoring command with `/tmp/gst-real-benchmark`. On the Mac, Apple's Vision uses its accurate mode and disables language correction, matching the app's primary native pass. Tesseract runs AUTO and SPARSE layout passes directly on the image. PaddleOCR uses RapidOCR's v6 small ONNX models. These are desktop OCR passes, with the actual mobile Dart GSTIN parser applied to their output. The browser's image scaling and native rotation retries are not replicated. ML Kit needs an instrumented mobile run.

The seller-detected metric counts invoices on which the expected supplier GSTIN was in the validated candidates. Seller-only counts one correct candidate. Wrong automatic candidate counts a sole accepted candidate other than the supplier (including buyer-only cases). The nearest raw token score measures normalized edit accuracy against the expected supplier text across contiguous 10–18-character OCR tokens. It uses the known answer to select the nearest token and is a diagnostic upper bound. Latency excludes model startup and includes image access and OCR. Combined results concatenate Vision and Paddle passes before validation; the combined latency is their summed measured times.

Do not call the live registry for generated GSTINs. Verify actual registration lookup separately with explicitly chosen real merchant examples and mock registry responses for bulk end-to-end workflow tests.

## Full benchmark (2,363 images)

Download all primary and additional configurations with:

```sh
python3 benchmarks/ocr/download_full.py /tmp/gst-full-benchmark
```

The grocery collection is obtained from the original Kaggle archive. Extract the 169 photo images under `/tmp/gst-full-benchmark/grocery` and use `real-grocery-full-manifest.json` as `manifest.json`. The manifest explicitly distinguishes reviewed seller IDs and unlabelled photos. The source metadata has no GSTIN ground truth.

Run each of the three engines using resumable output shards:

```sh
python3 benchmarks/ocr/full_run.py /tmp/gst-full-benchmark --engine vision --workers 1
python3 benchmarks/ocr/full_run.py /tmp/gst-full-benchmark --engine paddle --workers 3
python3 benchmarks/ocr/full_run.py /tmp/gst-full-benchmark --engine tesseract --workers 3
```

Progress can be published periodically with `python3 benchmarks/ocr/monitor_full.py /tmp/gst-full-benchmark artifacts/gst-ocr-full-progress.json`. The full report separates the training, validation and held-out test splits. It counts coverage across unlabelled real photos separately from exact accuracy on human-reviewed seller labels. Full-run PaddleCPU timings use one ONNX intra-op thread per worker and concurrent CPU workloads, so they should not be compared directly with the isolated pilot timings.
