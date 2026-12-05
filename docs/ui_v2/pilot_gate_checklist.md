# Retail pilot gate: build, run and check

Wave 2 does not start until this passes. Nothing in v2 has been compiled or run yet, so the first job is to get it building.

## 1. Build it

```bash
git checkout redesign-v2 && git pull
flutter pub get
flutter analyze                       # fix or report every error before going on
flutter test test/ui_v2               # all tests must pass
bash tool/check_ui_v2_colors.sh       # colour rule
flutter run   # v2 is on by default; add --dart-define=UI_V2=off to see the old screens
```

With `UI_V2=off` the old screens show, which is the rollback. Use a Retail business that has real products and customers. Take backups first, and run server migration `migration_082_customer_credit_ledger.sql` on a copy of the database, not on live data.

Report every analyzer error to the developer with the file and line. Expect some: no Dart in v2 has been compiled yet.

## 2. Devices

| Device | Why |
| --- | --- |
| A low-end Android (2 to 3 GB RAM) | Blur, shadows and animation cost |
| A mid-range Android | The usual customer phone |
| Light theme and dark theme on each | Both must look right |
| Font size set to largest, and to smallest | Nothing cut off |
| Reduced motion switched on | Animations must calm down |

Put the demo (ChatGPT tactile-luxury) beside the phone. For each screen ask: does it feel the same? Note differences in a screenshot pair.

## 3. Walkthrough (tick each)

Home and shell
- [ ] Retail opens to the new Home. Tabs: Home, Sales, Stock, Reports. Centre "New sale" opens the till.
- [ ] Back from any tab returns to Home, then leaves the app.
- [ ] Sales window figures match Sales History for today.
- [ ] Search opens the spotlight; typing an item, a barcode, a customer and an action each finds it.

Till (POS)
- [ ] Add items by tap, by search, by barcode scan. Quantity stepper animates.
- [ ] Edit a price in the cart (manager or owner). Cashier cannot, if that is their permission. Amounts show as naira with separators while typing.
- [ ] Discount, tax, wholesale price, multiple carts, saved cart, customer picker.
- [ ] Pay: cash, card, transfer, split payment (parts must add up to the total).
- [ ] Credit: pick a customer with a limit; room shown; deposit and due date; over-limit blocked; no customer blocked; offline blocked.
- [ ] Receipt: view, print, share. Create invoice: PDF opens and the invoice record exists on the server.
- [ ] Stock goes down once per sale. After an offline sale syncs, it appears once.

Sales history and refunds
- [ ] List, search, filters, date range, open a sale.
- [ ] Refund as manager or owner: partial and full; amount equals what was paid for those lines (discount and tax included); stock goes back in the right unit (a carton of 12 returns 12).
- [ ] Cashier sees "Managers and owners only" and cannot refund or delete.
- [ ] A recorded refund cannot be retried (no double refund).
- [ ] Store credit refund appears only for a customer who owes at least the refund, and lowers their debt.

Stock and reports
- [ ] Stock list: search, category, status chips (low, out of stock), edit, delete with confirm.
- [ ] Reports: Today, 7 days, Month, Custom. Totals equal Sales History. Export CSV opens in a spreadsheet and sums correctly.

Credit
- [ ] Tracker total equals the sum of customer balances.
- [ ] Record a payment: oldest sale clears first. Write off needs a note and a confirm.
- [ ] Set a limit. A cashier cannot open the tracker.

Session and multi-business
- [ ] Switch to a second business: no data from the first shows on any tab.
- [ ] A business with no type saved shows the unknown-type screen and Continue works.
- [ ] An expired Retail plan shows the renewal screen; Renew opens Subscription.

## 4. Feel (score each 1 to 5 against the demo)

Motion: page transitions, tap feedback, cart total roll, sheet open. Frame rate on the low-end phone (no visible stutter). Touch targets (44 dp or more). Text contrast in both themes. Status island notices readable. Anything that feels cheaper than the demo: write down what and where.

## 5. Pass rule

Pass when: analyze is clean, all tests pass, no step above fails on the mid-range phone, the low-end phone scrolls the till and lists without stutter, and the owner signs off the feel score (all 4 or above). Record results in a copy of this file and attach screenshots. Any failure becomes an issue before Wave 2.

## 6. Known gaps (not failures)

PDF export on Reports, business picker at sign-in, pharmacy product merge, and other business types still use the old screens.
