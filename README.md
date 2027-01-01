# GST Check

An Android and iOS receipt scanner with offline PaddleOCR, GST registration lookup, and receipt tax review. The Flutter web preview and Node API are also included.

## Repository layout

- `mobile/` — Flutter app, native camera and OCR integration, bundled model weights and GST reference data, tests.
- `server.js`, `registry.js`, `public/` — Node registration lookup API and web assets.
- `benchmarks/ocr/` — reproducible evaluation scripts and reviewed manifests.
- `artifacts/` — project brief, benchmark reports and demo receipt fixtures. Generated installable APKs and archives are kept locally or distributed as release assets.

## Local development

Copy `.env.example` to `.env`, enter the provider key locally, then run `npm ci` and `npm start`. Never commit the credential file. Run `flutter pub get` and `flutter test` inside `mobile/`; the [mobile README](mobile/README.md) describes native testing and build options.

## Deployment

Render builds the Node backend at the repository root using `npm ci` and starts it with `npm start`. Configure `GSTIN_API_KEY` and `GST_PILOT_TOKEN` as Render environment secrets. The Blueprint defines the free service, `/healthz` health check, and backend-only build filter. Build mobile clients with `GST_API_BASE` pointing to the HTTPS service and provide the authorized pilot configuration locally. No live provider key belongs in a client build or repository.
