# Data contract shared with the budget app

The budget app (repository `Budget-Online`, formerly `Budget-mobile`) uses the same Firebase data
as "קניות לבית", under `budgets/main/…`. **Before any change that touches stores, purchases or
categories, respect this contract.**

## Shared documents
- `settings/store_<id>` (written by both apps, read by both): `type='shop_store'`, `name`, `order` (number), `deleted`
- `items/shop_<product>_<n>` (written by the shopping app, read by the budget): `ym` ('YYYY-MM'), `categoryId`,
  `day` (1-31 or null), `note` ('product – store' or 'product'), `agorot` (integer), `store`,
  `source='courses'`, `deleted`
- `items/shop_rcpt<receipt>_<n>` (written by the shopping app, read by the budget): **one purchase per
  photographed receipt and per budget category**, same fields as above; `note` = 'קבלה – store',
  `agorot` = total of the receipt's products in that category. The product-by-product detail stays
  in the shopping app (`settings/shop_h_*`).
- `items/<id>` (purchases entered in the budget, read by the shopping app for totals): `ym`, `categoryId`,
  `day`, `note`, `agorot`, `store`, `deleted`
- `entries/<ym>_<category>` (written by the budget; the shopping app only to carry over an amount
  already entered): `ym`, `categoryId`, `agorot` (or null), `deleted`
- `categories/<id>` (written by the budget, read-only for the shopping app): `name`, `kind`
  ('income'/'expense'), `order`, `archived`, `deleted`
- `settings/shop_sec_*`, `shop_p_*`, `shop_img_*`, `shop_h_*`, `shop_rcpt_*`: specific to the shopping app. The budget
  only reads the `store` field of `shop_product`.
- `settings/tab_*` and `settings/labels`: specific to the budget, do not touch.
- "קניות" (shopping) category: id `def_exp_05` (the budget also recognises it by its name). A budget
  category named after a store directly receives that store's purchases.

## Rules
1. Never rename or delete an existing field or identifier (`shop_store`, `source='courses'`,
   `store`, `def_exp_05`, the `store_` and `shop_…` prefixes). A new field is allowed only if it is
   optional.
2. Delete = `deleted: true`, never remove the document.
3. Modify = rewrite the whole document keeping its other fields (`{...old, change}`).
4. Amounts in agorot (integers), months in YYYY-MM format, store names without leading or trailing spaces.
5. `updatedAt` is filled in by the server (REQUEST_TIME): never write it by hand. The last
   write wins, document by document.
6. Each app ignores unknown types in `settings` and unknown fields.
7. The amount of a cell = the sum of its purchases if there are any, otherwise `entries`. Before adding the first
   purchase to a cell that already has an amount, that amount becomes a purchase line.
8. The offline versions of the budget have no synchronisation: this contract does not concern them.

## Before releasing
- The tests must pass.
- Check: a store added in either app appears in the other; a purchase sent from
  the shopping app appears in the budget's shopping calculator, under the right store.
- If the contract has to change (new shared field), tell the owner so the contract document
  (SHARED_FORMAT.md) can be updated in the budget project.
