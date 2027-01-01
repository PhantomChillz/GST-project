# GST Check

Point the camera at an Indian receipt or choose a receipt photo. GST Check extracts the seller’s GSTIN and starts the registration lookup in the app. If it detects several GSTINs, select the seller’s number. Receipt images stay on the device. The server receives only the GSTIN.

## Connect the lookup

The selected trial is [gstinapi.in](https://www.gstinapi.in/docs). Set `GSTIN_API_KEY` in the root `.env` and restart the Node server. This key takes priority. A real lookup through the project backend confirmed the sample receipt GSTIN. Trial credits are finite. The server rejects sandbox fixtures and records for a different GSTIN.

Create an IndiaCos account and set `INDIACOS_API_KEY` in the root `.env`. Use `.env.example` as a reference. IndiaCos is selected first when its key is present. Its one-time ₹50 signup credit covers about 125 successful lookups at the published rate. The backend asks for a refresh, but IndiaCos can reuse a portal reading from the last 30 days. The app displays the portal reading date with the source and withholds a verdict while a refresh is pending or a recent date is unavailable. Exhausted credits stop lookups without an automatic top-up. [IndiaCos signup](https://indiacos.com/signup) · [IndiaCos terms](https://indiacos.com/terms) · [API documentation](https://indiacos.com/api/docs)

Appyflow and Sandbox are also supported. In testing, Appyflow’s free credits returned a sandbox record for a different GSTIN, so a real lookup through that provider needs production credits. Keep all keys on the server. Without a provider configured, the app reports that live search is unavailable.

From the workspace root, run `npm ci` and `npm start`. Restart the server after changing `.env`.

If the key works but the IndiaCos wallet shows ₹0, look for **Verify mobile** in the IndiaCos dashboard to claim the signup credit. If the credit is added to the same wallet, the running app can use it without another key or restart. [IndiaCos signup guide](https://indiacos.com/blog/indiacos-signup-api-key)

## Offline OCR

The Android and iOS scanner uses PP-OCRv6 small detection and recognition, with the bundled RapidOCR orientation model. All weights run locally through ONNX Runtime. The 30 MB asset pack requires no OCR account or network connection. Apple Vision and Android ML Kit provide fallback recognition when PaddleOCR does not return a checksum-valid GSTIN. The web version continues to use its existing OCR engine. iOS requires version 16 or later.

Model preparation is reproducible with `benchmarks/ocr/export_mobile_models.py`, using RapidOCR 3.10.1, ONNX Runtime 1.23.2 and ONNX. The model keeps the original learned weights and adds CTC index and score reduction operators. The mobile connected-component detector and rotated cropping differ from the desktop OpenCV postprocessing, so the earlier desktop accuracy figures are not mobile measurements. Model licenses are bundled under `assets/ocr/`.

The optional five-photo public invoice test runs on a simulator with `flutter test integration_test/real_receipt_ocr_test.dart -d <device-id> --dart-define=OCR_REAL_FIXTURES=<absolute-path-to-pilot-real>`. Download the published fixtures using `python3 benchmarks/ocr/download_real.py benchmarks/ocr/.data/pilot-real` from the workspace root. Test GSTINs are checked locally without a registry request. On 1 January 2027, the iPhone 17 Pro simulator independently recognized all five seller GSTINs (five photos, three distinct suppliers) with PaddleOCR and the complete photo pipeline. The direct primary-engine passes took approximately 4.1–7.4 seconds in the debug simulator. The synthetic integration checks and all 20 Flutter unit/widget tests passed. Android arm64 built successfully, with physical-device camera testing still pending.

## Run the mobile app

Run `flutter pub get` in this directory. For a normal mobile build, pass `--dart-define=GST_API_BASE=https://your-backend.example` to Flutter and use an HTTPS backend.

For a local development backend, start the Node server first. On a Mac with a running iOS simulator, use `flutter run --dart-define=GST_API_BASE=http://127.0.0.1:3000`. For a USB-connected Android phone with debugging enabled, run `adb reverse tcp:3000 tcp:3000`, then use the same Flutter flag. The Android Studio emulator can reach the Mac via `http://10.0.2.2:3000` if the server is listening on an address accessible to it. Use a physical phone to test the live camera.

## Run the browser preview

From this directory, run `flutter build web --no-web-resources-cdn`. Start the server from the workspace root and open <http://localhost:3000>. Browser camera access requires localhost or HTTPS.

## Check the tax on a restaurant receipt

Open **Check GST charged**. The app reuses the last scan or reads a selected photo. Review the prefilled fields against the bill, then confirm that the amounts belong to one restaurant-service tax summary and select the premises classification. It checks CGST and SGST or UTGST amounts, any printed rates, and the printed GST total against the applicable split. The check runs locally. This rule set covers invoices dated 1 April 2025 through 31 December 2026. Use the official sources shown in the result to review the rule.

Run `flutter test` for GSTIN extraction, restaurant rule calculation, and screen flow. To run native photo OCR fixtures on a connected device or iOS simulator, use `flutter test integration_test/photo_ocr_test.dart -d <device-id>`.

## Check invoice items

The item checker reuses receipt OCR and supports editing and adding rows. Search the bundled HSN/SAC directory by code or description. Confirm the tax split and applicable rule for each line. The check handles separately printed taxes and tax-inclusive line values after discounts. The goods rate pack covers 22 September 2025 through its 5 November 2026 verification date. Selected service rules cover restaurants, IT, hotel rooms, salons, laundry and telecommunications. For hotel rooms, enter the before-tax value per room per day. The checker flags a positive GST Compensation Cess amount when a verified nil rule applies. Special valuation and unsupported cess cases require review. For unsupported rates and dates, the app can check arithmetic against a user-entered rate and an HTTPS government source. This keeps the line in **Needs review**.

The catalog source is the [GSTN workbook](https://tutorial.gst.gov.in/downloads/HSN_SAC.xlsx). The normalized catalog and Gazette-derived goods rules are from [bharat-mcp](https://github.com/nansa1/bharat-mcp), with its MIT license bundled. Each result links to the underlying notification. The app uses the date of the applicable rule, which may require confirming the time of supply before selecting an entry.

## Pilot backend deployment

The root `render.yaml` defines an HTTPS Node API pilot. Connect an authorized repository to Render and set `GSTIN_API_KEY` as a service secret. The free service can cold-start after inactivity. Build mobile clients with the resulting HTTPS origin as `GST_API_BASE`. The API blueprint serves the Node API. The optional Flutter web preview requires its own build. For iPhone deployment, use the authorized Apple signing team and a connected test device or TestFlight. [Render free service details](https://render.com/docs/free) · [Apple distribution](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases/)
