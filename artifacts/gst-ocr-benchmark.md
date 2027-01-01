# GST Check OCR evaluation

31 December 2026

## Pilot results

The same production Dart GSTIN extractor was applied to each engine's OCR output. These desktop tests used private local processing and generated no registry requests.

| Model | Synthetic seller found (48) | Real seller found (5) | Wrong sole candidate (synthetic / real) | Median synthetic / real |
| --- | ---: | ---: | ---: | ---: |
| Apple Vision Accurate | 35 (72.9%) | 3 (60%) | 10 / 1 | 140 ms / 731 ms |
| Tesseract AUTO + SPARSE | 29 (60.4%) | 0 (0%) | 6 / 0 | 1,226 ms / 8,533 ms |
| PP-OCRv6 small | 45 (93.8%) | 4 (80%) | 2 / 1 | 1,276 ms / 5,193 ms |
| Vision + Paddle combined | 45 (93.8%) | 4 (80%) | 2 / 1 | 1,424 ms / 6,109 ms |

Paddle recovered 14 of 16 synthetic phone-photo seller GSTINs, versus 6 for Vision and 4 for Tesseract. On the user's actual Ambrocia's restaurant image, Paddle read the printed line exactly as `33ABJFM149Q1ZJ`. The supplied string has 14 characters, so the app should display it as incomplete and must not request a registry lookup for that string.

## Dataset selection

- [Indian GST invoices](https://huggingface.co/datasets/Divya52/indian-gst-invoices) by Divya52 provides 2,000 synthetic invoices with supplier and buyer GSTINs, line items, tax amounts and image-degradation categories under CC BY 4.0. We downloaded 48 held-out test images across four layouts and three conditions.
- [Indian Grocery Tax Invoice Image Dataset](https://www.kaggle.com/datasets/surajitsadhukhan/indian-grocery-tax-invoice-image-dataset) by Surajit Sadhukhan provides 169 real images under CC BY 4.0. We downloaded and manually labeled five photos from three distinct suppliers.
- [Synthetic Hindi Business Documents](https://huggingface.co/datasets/hyperbots-inc/synthetic-hindi-business-documents) provides 130 annotated documents under CC BY 4.0, including 19 GST invoices and 19 receipts or cash memos.
- [SROIE enriched receipt dataset](https://huggingface.co/datasets/arvindrajan92/sroie_document_understanding) provides 652 receipt images with line labels. It is useful for generic receipt OCR and layout tests. It does not supply Indian seller GSTIN ground truth.

## Decision

PP-OCRv6 small is the leading replacement candidate. The current native model can supply fast live-frame detection, with Paddle reading a sharp captured crop on failure or uncertainty. The pilot found a critical seller-selection issue. A valid buyer GSTIN can pass validation when the seller is unreadable. The scanner must distinguish seller and buyer before automatic lookup or ask for explicit selection. Combining engines alone did not eliminate that error.

A release decision requires the remaining real photographs to be transcribed, additional distinct merchants and consumer receipts, a physical-device ML Kit/Paddle benchmark, and a complete app-flow test including correct seller selection and simulated provider outcomes. No generated GSTIN should be sent to the live registry.

One held-out clean invoice (syn_0_00000) also passed the browser workflow: both GSTINs were detected, no request was made before selection, exactly one mocked request followed seller selection, and the active verdict was displayed. This is an initial end-to-end check, with broader app-flow coverage still pending.

The raw engine benchmarks did not include all app image preprocessing and fallback passes. These results compare the tested configurations on this Mac, with no claim of mobile timing or population-level accuracy. Scripts and labeled manifest files are in `benchmarks/ocr`; detailed aggregate counts are in `gst-ocr-benchmark-results.json`.
