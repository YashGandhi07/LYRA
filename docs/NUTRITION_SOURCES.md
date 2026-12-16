# Nutrition data sources

Checked 16 Dec 2026 from each provider's published pages (links below). **No source is connected yet:** every
request is refused in code (`FoodSourceConsent`) until the owner approves it. Parsers and request builders are
tested offline with made-up responses in the documented shape; each mapping must be re-checked against one live
response on first approved use.

| Source | What it adds | Licence / terms | Access | Limits | What LYRA would send |
|---|---|---|---|---|---|
| USDA FoodData Central | Generic and branded foods, per 100 g | Public-domain data (CC0 per data catalogues; not yet confirmed on fdc.nal.usda.gov itself). Keys must be kept private; keys found in public code are deactivated | Free api.data.gov key, **the user's own**, kept in the Keychain, sent as a header | 1,000 requests/hour per key | The food name typed |
| Canadian Nutrient File (Health Canada) | Canadian generic foods, per 100 g (2015 online; 2026 edition as CSV) | Open Government Licence – Canada; attribution required | Official JSON API, no key; or bundle the CSV | Not published | The food code |
| Open Food Facts | Barcodes of packaged foods (crowd-sourced) | ODbL: attribution and share-alike for a derived database; usage form requested | No key; custom User-Agent required | 100 product reads/minute | The barcode |

Attribution strings are in `FoodSourceID.attribution` and must be shown with the data.

Design decisions:
- One request per user action, 10-second timeout, no background lookups, no retries loops.
- Results are proposals: the user picks a food and confirms the amount; values are saved with the source and its ID.
- Open Food Facts is crowd-sourced, so its values are labelled with the source and still pass `FoodValidator`.
- Bundling the CNF CSV (offline, no network) is an alternative to its API; it is a download and needs approval.

Sources: [FDC API guide](https://fdc.nal.usda.gov/api-guide), [FDC key signup](https://fdc.nal.usda.gov/api-key-signup),
[api.data.gov manual](https://api.data.gov/docs/developer-manual),
[CNF on open.canada.ca](https://open.canada.ca/data/en/dataset/90a31d6a-9131-4f31-a156-cd1f3b2717fe),
[CNF download files](https://www.canada.ca/en/health-canada/services/food-nutrition/healthy-eating/nutrient-data/canadian-nutrient-file-2015-download-files.html),
[Open Food Facts API](https://openfoodfacts.github.io/openfoodfacts-server/api),
[Open Food Facts licence](https://openfoodfacts.github.io/openfoodfacts-server/api/tutorials/license-be-on-the-legal-side),
[Open Food Facts API conditions](https://support.openfoodfacts.org/help/en-gb/12-api-data-reuse/94-are-there-conditions-to-use-the-api).
