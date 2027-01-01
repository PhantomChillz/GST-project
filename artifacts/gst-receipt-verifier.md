# GST Receipt Verifier

Product brief and proposed implementation · 31 December 2026

## Product idea

Build a mobile app for people who want to check the GST charged on an Indian receipt. Point the phone at the bill and read the seller’s GSTIN from the live camera preview without pressing the shutter. Start by checking the seller’s registration. In the second phase, check whether the GST charged on the bill is appropriate and explain the result. Android and iOS are the proposed mobile targets. A web version is optional.

GSTN’s e-Services app already documents camera text scanning, taxpayer search, and a green check for active registrations. The proposed experience focuses on reading the seller’s GSTIN from a consumer receipt with minimal input, followed by explaining the tax actually charged on that receipt. [GSTN e-Services app manual](https://tutorial.gst.gov.in/downloads/news/gstn_eservice_app_manual_v3.pdf#page=3)

## Phase 1 · Verify the seller’s GST registration

1. Open the live scanner and point it at the part of the bill containing the seller’s GSTIN. Taking a photo and importing one from the gallery are alternative ways to scan.
2. Run optical character recognition (OCR) on the phone. Look near labels such as “GSTIN” or “GST No.”, check the identifier’s format and check character, and wait for a clear candidate across frames. Ask the user to select the seller’s number when the receipt shows multiple valid GSTINs. Ask for a clearer image if the GSTIN is unreadable.
3. Automatically send the extracted or selected GSTIN to the backend and show the result in the app. Receipt images and scan frames stay on the phone.
4. Show the verdict first, followed by the GSTIN, registered legal and trade names, taxpayer type, registration and cancellation dates where available, and when the lookup ran. Include expandable details and a copyable JSON view of the permitted lookup fields. The seller’s name on the bill can be compared with the registered name. [GST Portal taxpayer search guide](https://tutorial.gst.gov.in/userguide/taxpayersdashboard/Search_Taxpayer_manual.htm)

| What the lookup returns | What the user sees |
| --- | --- |
| Active | Green tick and **GST registration is active** |
| Confirmed non-active status, such as cancelled or suspended | Red cross and the reported status |
| No matching record | **No matching GST registration found**, with a prompt to review the GSTIN |
| Unreadable GSTIN, unavailable lookup, or status that does not support a verdict | A neutral message that explains the issue and the next step |

## Phase 1 · Implementation options

| Option | Trade-off | Decision |
| --- | --- | --- |
| Flutter with on-device OCR | Shared Android and iOS UI. Live camera frames and OCR need testing together on both platforms. | **Implemented.** Flutter camera with ML Kit on Android and Apple Vision on iOS. |
| Native Kotlin and Swift apps | Direct camera and OCR control with separate mobile codebases. | Use a small native scanner bridge within Flutter if its camera or OCR integration needs it. |
| Mobile-friendly web app | Easy to share by link. Camera behavior varies across browsers and devices. | Optional companion. The release target is the mobile app. |
| Cloud receipt OCR | Can help with complex layouts. Requires transmitting images and adds network latency and per-scan cost. | Keep Phase 1 OCR on the phone. |

[Flutter camera package](https://pub.dev/packages/camera) · [ML Kit on Android](https://developers.google.com/ml-kit/vision/text-recognition/v2/android) · [Apple Vision](https://developer.apple.com/documentation/vision/recognizing-text-in-images)

A small Node.js backend keeps provider credentials off the phone, normalizes results, and handles timeouts and rate limits. The active trial provider is gstinapi.in. A request through the backend and a browser scan confirmed that it returns TATA STARBUCKS PRIVATE LIMITED and an Active status for the supplied receipt's GSTIN. Compare a wider set of real trial results with official taxpayer search before public rollout. [gstinapi.in API docs](https://www.gstinapi.in/docs) · [Official taxpayer search](https://services.gst.gov.in/services/quicklinks/searchtxp)

### Build order

1. Prototype live GSTIN detection on one physical Android phone and one iPhone. Use the supplied coffee receipt alongside clean, faded, glared, rotated, and multi-GSTIN receipts. Check that both platforms can read a stable GSTIN without a photo.
2. Build the review and result screens using labeled test data while evaluating production provider access. Test active, cancelled, suspended, no-record, offline, and provider-error cases. Measure how often the scanner selects the correct seller GSTIN and how long that takes.
3. Connect the live lookup and compare a set of responses against the official GST Portal. Verify that the provider’s business names and statuses map to the correct display and that no failed lookup shows a green tick or a confirmed inactive status.

## Phase 2 · Check the GST charged on the bill

The first restaurant and takeaway check is available under **Check GST charged**. It reuses OCR, allows corrections, and compares the CGST and SGST or UTGST amounts and printed rates with the applicable 5% or 18% rule. It checks the printed GST total against the sum of its components when available. The user confirms that the amounts come from a single restaurant-service tax summary and identifies whether the bill is from specified premises. The check runs on the device and covers invoices from 1 April 2025 through 31 December 2026.

The product scope is bill-wide GST verification for goods and services. The restaurant check is the first implemented rule.

**Check invoice items** now imports recognized rows, lets the user edit them, searches the bundled HSN/SAC directory, and reconciles checked lines against printed total GST. The goods pack covers dates from 22 September 2025 through 5 November 2026. Selected service rules include restaurants, IT, hotel rooms, salons, laundry and telecommunications. The hotel checker uses the before-tax value per room per day. The app detects a positive compensation cess charge where its verified notification prescribes nil. Unsupported rates, dates and special valuation cases stay in review. A user-entered rate and government source can be used for an arithmetic check on unsupported lines. [GSTN catalog workbook](https://tutorial.gst.gov.in/downloads/HSN_SAC.xlsx) · [Gazette goods schedule](https://egazette.gov.in/WriteReadData/2025/266209.pdf) · [Hotel GST FAQ](https://www.pib.gov.in/PressReleasePage.aspx?PRID=2167151)

1. **Read the entire invoice.** Extract the invoice date, seller GSTIN, place of supply when printed, item descriptions, printed HSN or SAC codes, quantities, prices, discounts, taxable values and tax summaries. Let users edit the extracted fields.
2. **Classify each line.** Use HSN for goods and SAC for services. Check a printed code against the item description. If the code is missing or doubtful, suggest candidates from the official code catalog. Ask for the product or service detail that distinguishes plausible candidates. The merchant’s registration can provide context. [GST Portal HSN/SAC search guide](https://tutorial.gst.gov.in/userguide/taxpayersdashboard/Search_HSN_SAC_Tax_Rates_manual.htm) · [GSTN catalog download instructions](https://tutorial.gst.gov.in/downloads/news/advisory_on_search_hsn_code_functionality_final.pdf)
3. **Apply the rule in effect on the invoice date.** Keep classification data separate from effective-dated rate rules, exemptions and conditions sourced from notifications and amendments. Handle mixed rates, CGST with SGST or UTGST, IGST, cess where applicable, discounts, tax-inclusive prices, and rounding. Record the source and the inputs used for each rule. [CBIC GST rate schedule](https://cbic-gst.gov.in/hindi/gst-goods-services-rates.html) · [Example of a date-dependent rule](https://www.gstcouncil.gov.in/sites/default/files/2025-01/ctr05-2025.pdf)
4. **Explain the result.** Show each line’s code, rate and tax charged, expected amounts, difference, and official source. Reconcile the invoice tax summary. Mark unresolved lines **Needs review** and name the missing fact. Show how much of the invoice was verified so a partial check cannot appear to verify the whole bill.

The supplied takeaway receipt lists SAC **996331**, taxable value **₹570.00**, and **₹14.25 CGST + ₹14.25 SGST**. The arithmetic gives **₹28.50 in tax, or 5%**. Phase 1 would check the seller’s current registration. Phase 2 would confirm whether the 5% rule applied to this particular transaction. [CBIC services classification](https://cbic-gst.gov.in/hindi/pdf/central-tax-rate/Notification11-CGST-Annexure.pdf#page=3)

Build the shared invoice model, code search, and line-item review first. Then add rate rules with test bills covering goods, services, mixed rates, tax-inclusive pricing, and missing product details. Use a local code catalog and deterministic checks to keep the first implementation free of per-scan classification fees. Broad coverage depends on maintaining the rules and the invoice providing enough evidence to decide each line.

## Standalone mobile release and live lookup

- Ship signed Android and iOS builds that work on physical phones independently of the development computer. Run OCR and tax checks on-device. Send the detected GSTIN over HTTPS to a hosted backend with the provider credential stored server-side.
- The selected provider has passed real active-record and no-record tests. Cancelled and suspended results pass adapter tests with fixtures. Validate a known live cancelled or suspended registration before a public release. Keep usage within the real-record trial credits during development.
- Treat a successful in-app lookup and physical-device camera testing as release acceptance checks. The current APK and iOS Simulator package are development builds.

GSTN lists onboarded GST Suvidha Providers. IRIS IRP also documents a Get GSTIN Details API in its authorized e-invoice API suite. Verify that any offer explicitly allows a consumer receipt app to look up arbitrary merchants and confirm the production quota and cost before adopting it. [GSTN GSP directory](https://gstn.org.in/gsp-ecosystem) · [IRIS IRP API scope](https://einvoice6.gst.gov.in/content/core-apis-wiki/)
