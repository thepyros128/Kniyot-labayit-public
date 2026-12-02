# קניות לבית — household shopping list (Android)

A Flutter shopping-list app for a household, with a Hebrew user interface. It syncs between the
household's phones through Firebase (e-mail / password accounts) and is linked to a household
budget app that uses the same data.

This is the public version of the project: it contains no secrets (no Firebase configuration,
no allowed e-mail addresses, no API keys, no signing keys).

## Features
- Sections (food and groceries, cleaning, hygiene and personal care, electrical appliances,
  clothing, kitchen and household items, miscellaneous by default): rename, add, reorder and
  change the icon. The same sections appear in the three tabs.
- **Shopping list (רשימת קניות)**: products to buy, per section, with photo, quantity and note.
- Checking a product off: store, price and date are optional; it moves to **Bought (נקנו)**.
- **Bought (נקנו)**: "return to list" puts the product back in the list, blank (for recurring shopping).
- **History (היסטוריה)**: all purchases, by section and by month, with totals and search.
- One photo per product (camera or gallery), synchronised.
- **Receipt scanning**: photograph a receipt and the AI reads the store, the date and the items.
  The items are matched to the sections and categories, and one budget line is created per
  receipt and per category.
- **Shopping list from product photos**: photograph products (for example the empty ones in the
  kitchen) and the AI recognises them and adds them to the list; the user enters the quantities.
- Suggested stores: a list shared with the budget app (`settings/store_*`), then the stores already used.
- Works offline: changes are sent when the connection comes back.

## Link with the budget app
- A purchase with a price becomes a line of the monthly calculator in the budget app: in the
  budget category named after the store if it exists, otherwise in the category of the section
  (a "shopping" category by default).
- "Cancel" right after checking a product off removes the purchase; putting it back in the list
  or deleting it keeps the purchase.
- A scanned receipt creates one budget line per receipt and per category.
- Data lives under `budgets/main`: `settings/shop_*` (sections, products, photos, history),
  `settings/store_*` (stores), `items/shop_*` (purchases). No Firestore rule needs to change.
- The exact data contract shared with the budget app is described in [SHARED_FORMAT.md](SHARED_FORMAT.md).

## Building
The app needs these values at build time, passed with `--dart-define`:

```
flutter build apk --release \
  --dart-define=FIREBASE_API_KEY=... \
  --dart-define=FIREBASE_PROJECT_ID=... \
  --dart-define=ALLOWED_EMAILS=a@example.com,b@example.com \
  --dart-define=GEMINI_API_KEY=...
```

- `FIREBASE_API_KEY`, `FIREBASE_PROJECT_ID`: the Firebase project used for sync and sign-in.
- `ALLOWED_EMAILS`: comma-separated list of the e-mail addresses allowed to sign in.
- `GEMINI_API_KEY`: key for the Gemini API, used for receipt scanning and product photos.

The signing keys (`ci/upload-keystore.jks`, `ci/key.properties`) and any key files are
git-ignored and never committed. Without them the release APK is signed with the debug key.

`.github/workflows/android.yml` (script `ci/build_android.sh`) runs the analysis and the tests and
builds a test APK on every push to `main`. The log of each build is pushed to the `ci-logs` branch.

## Code layout
| File | Role |
|---|---|
| `lib/store.dart` | local data, upload queue, history, photos, link with the budget |
| `lib/sync.dart`, `lib/firestore.dart`, `lib/auth.dart` | synchronisation, Firestore (REST), sign-in |
| `lib/receipt_ai.dart`, `lib/product_ai.dart` | Gemini prompts and parsing for receipts and product photos |
| `lib/config.dart` | Firebase identifiers and allowed e-mail addresses (from `--dart-define`) |
| `lib/texts.dart` | all user-visible texts (Hebrew) |
| `lib/ui/` | screens: list, bought, history, sections, receipt, photo list, sign-in |
| `ci/`, `tool/patch_android.py` | Android build script and post-`flutter create` patches |
| `test/` | tests for the data, the synchronisation and the AI parsing |

No household data (lists, purchases, photos) is stored in this repository: it all lives in Firebase.
