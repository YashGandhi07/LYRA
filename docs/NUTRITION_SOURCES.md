# Nutrition data sources

Checked 16 Dec 2026 from each provider's published pages (links below). The owner approved all three on 16 Dec 2026.
In the app each is still **off until the user turns it on** (Health settings → Food databases); requests are refused
in code (`FoodSourceConsent`) otherwise. CNF and Open Food Facts mappings were checked against one live response each
([ACCURACY.md](ACCURACY.md)); USDA waits for the owner's key.

Indian food composition (investigated 16 Dec 2026; nothing downloaded):
- **IFCT 2017** (Longvah et al., National Institute of Nutrition, ICMR, Hyderabad) is the authoritative source. FAO's
  catalogue lists it as free access, as a PDF (nin.res.in/ebooks/IFCT2017.pdf) and a mobile app, with **no reuse
  licence stated**. Community repackagings (nodef/ifct2017: AGPL-3.0 code; @ifct2017/compositions: MIT) license
  their code, not NIN's values. So LYRA must not bundle or redistribute IFCT values without NIN's written permission.
- Usable now without new permission: USDA FDC's survey foods (FNDDS) include many South Asian dishes (CC0, already
  approved; needs your key), Open Food Facts for packaged Indian products, CNF for ingredients via the aliases, and
  values you read from IFCT yourself and type in (stored as your own entry, source "manual").
- Option for the owner: ask NIN for permission to include IFCT 2017 values; only then a download would be requested.

How the app uses them (`LYRA/Nutrition/FoodLookup.swift`):
- **CNF**: the food list (about 5,700 foods, 470 KB) is downloaded once, refreshed after 90 days, and searched on the
  device (`FoodSources.searchCNF`), so search words never leave the phone. Only the chosen food's code is sent.
  Gap found on the real list: CNF has no "dal" entry. The search now suggests the database's own word for 27 common
  South Asian names ("dal" → "lentils", "roti" → "chapati", "dahi" → "yogourt"), each checked against the real list;
  poha and lassi have no CNF entry and get no alias. Suggestions are search words only: no values are borrowed, and a
  cooked dish's oil or ghee is still asked about separately.
- **USDA FDC**: searched when the user submits, with their own key from the Keychain (this device only).
- **Open Food Facts**: a scanned barcode not in the user's foods is looked up; the product is saved to their foods.
- Turning a source off deletes its cached data; Delete all data removes the choices, the list and the key.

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
