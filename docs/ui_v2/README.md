# ManageCare UI v2 (branch: `redesign-v2`)

**Design target: the Flagship Tactile-Luxury demo, exactly the same design feel and more. See `design_target.md`. It overrides anything else.**

Long-lived branch for the restructuring in the ManageCare Restructuring Blueprint
(14 November 2026). The current app on `main` keeps shipping and being fixed
while this is built.

## Rules
1. **Nothing merges into `main` until the pilot and the final sign-off pass.** No pull request to `main`, no release builds from this branch.
2. **Bug fixes for the live app happen on `main`.** Do not fix old screens here.
3. **Keep this branch current:** `git checkout redesign-v2 && git merge main` at least weekly, so main's fixes are not lost. Merge, do not rebase, once the branch is shared.
4. **Additive first.** New code goes in the folders below. Old files are edited only to route through the `UiV2` flag, and old screens are deleted only at sign-off.
5. **No `pubspec.yaml` version bump** on this branch.

## Layout (all new, beside the existing folders)
```
lib/design/                design tokens, theme, type, motion, icons, lottie registry
lib/design/components/     shared components
lib/business_profiles/     BusinessProfile + one file per business type
lib/shared_features/       checkout, receipt, plan_journey, inventory, work_feed
lib/templates/             catalogue_cart, booking_schedule, rooms_tables
lib/features/retail/       pilot: retail-only screens and state
```

## Switching v2 on (planned)
`UiV2.enabledFor(businessType)` is checked where the router builds the home and sales screens.
v2 is on by default: every migrated business type (retail, bakery, petroleum, gas) gets the v2 screens from login, and other types keep their legacy screens. To narrow it use `--dart-define=UI_V2=retail`; to roll back to the old screens everywhere use `--dart-define=UI_V2=off`.
Turning it off returns that business to the old screens.

## Order of work
Wave 1 Retail (pilot) -> gate -> Wave 2 catalogue and cart -> Wave 3 booking and schedule
-> Wave 4 rooms and tables -> Wave 5 Administrative Services and Real Estate.

## Status
- Phase 1 (foundation): `lib/design` tokens, motion and five components; `lib/business_profiles` contract and Retail profile; `lib/shared_features/ui_v2.dart` flag; `tool/check_ui_v2_colors.sh`; tests in `test/ui_v2/`; `docs/ui_v2/retail_baseline.md`.
- Not yet verified by `flutter analyze` or `flutter test`: run both before building on this.
- Phase 2 (demo-parity primitives): `AmbientBackground`, `GlassSurface`, `StaggerIn`, `StatusIsland`, `PillTabBar`, bundled fonts (pubspec.yaml `fonts:`), tests in `test/ui_v2/phase2_test.dart`.
- Phase 3 (Retail home view): `HeroKpiCard`, `HoloTilt`, `OdometerText`, `SparklineDraw`, `SwipeRow`, `QuickActionsGrid`, `PlanSummaryCard`, `lib/features/retail/home/` (view and data, no provider access), `test/ui_v2/phase3_test.dart`.
- Phase 3c (multi-business): session phases, per-business profile states, `TenantScope`, v2 switcher sheet, `SessionGate` with skeletons, provider adapter, `test/ui_v2/session_test.dart`. See `multitenant.md`.
- Phase 3b (retail wiring): `lib/features/retail/home/retail_home_screen.dart` connector (providers read here only); `routes/app_router.dart` retail case switches on `UiV2.enabledFor('retail')` (one edit; default build unchanged). Delta, count and 7-day trend come from `retail_sales_summary.dart` (one `fetchSales` call, tested in `sales_window_test.dart`). Next: plan journey, catalogue-cart template.
- Phase 4a (plan journey): `lib/shared_features/plans/` tier cards, billing-length chips, confirm sheet, `planChoicesFor(businessType)` reading the existing catalogue; payment stays with the caller. Tests `plan_journey_test.dart`. Not yet routed.
- Phase 4c (Retail POS): `lib/features/retail/pos/retail_pos_screen.dart` on the template; `Routes.retailPos` flagged like the home. The v2 cart is copied into the provider cart at checkout and `RetailProvider.checkout` runs unchanged (stock check, offline queue, upload). Now covered: wholesale/retail mode, **editable price per line (catalogue row and checkout line, shared `showPriceEditor`)**, tax from the business rate, discount, split payments (must add up), store picker, several open carts, offline-queued notice on the receipt. **Currency:** `formatNairaPrecise` (kobo only when present) for every unit price, line and total; `NairaInputFormatter` groups thousands while typing in all money fields; `parseNaira` reads them back. Also done: saved-customer picker (search by name or phone; id and email sent; customer totals updated after an uploaded sale, as the old POS does), per-line retail/wholesale chips, and open carts saved per business under their own key (`ui_v2_pos_carts_<businessId>`; restored against today's prices and stock, with a notice when lines are dropped or reduced). Still missing: **credit sales**, which need a backend decision (there is no debt or balance field on sales or customers today). **Parity audit against `sales_screen.dart` (done):** fixed tax (now typed at checkout, default 0, like the old POS, not read from the business); fixed stock caps for wholesale sale units (a carton uses 12 base units); fixed `fullName` for the worker name; hid fuel and gas products like the old POS; added the post-sale steps (customer receipt email, owner alert and log, order-success email on `email_receipts` plans, pending-sync badge, offline in-memory stock) in `retail_post_sale.dart`; added a Print or share receipt button that opens the existing `ReceiptManager`. **Then added:** worker permissions for price edit and discount (same `WorkerPermissions` rules, enforced inside `CartState` and on restore, not only hidden in the UI); camera and handheld barcode scanning with the old matching rules and analytics event; store filter that reloads products and sets the checkout store; refresh, Sales history (reuses the existing screen, which holds sale details and returns/refunds) and Customer tracking buttons. **Sales history (v2):** `lib/features/retail/history/` redone on the same data calls as the old screen (paged history, device-only offline sales merged on All/Completed, today/7-day/month totals or a custom range, delete with stock restore, refund, print, sync button). New: working search over reference, customer and product, a skeleton while loading, retry on failure, an action sheet per sale. Sale detail and the refund form are still the old screens. Logic is in pure files (`sale_summary.dart`, `sales_pager.dart`) with tests in `history_test.dart`. **Router safety:** the three flagged routes now go through `UiV2Switch`, which checks the current business's type as well as the flag, so shared routes like Sales history never show retail screens to other business types. **Observation, not changed:** the old history lets any role delete a sale (stock is restored); there is no permission check. **Invoice (v2):** a Create invoice button in the checkout sheet (`retail_invoice.dart`, pure maths in `invoice_builder.dart`) makes the same PDF through `PdfInvoiceGenerator`, with the cart's typed prices, per-line wholesale labels, tax percent and discount (the old invoice always used 0 and 0) and the customer chosen in the sheet; checks the `basic_sales` plan feature like the old flow; offers Print and Share (Download on web). If saving the invoice record fails, the PDF is still delivered and the island says it was not saved (the old flow stopped). **Sale details and refunds (v2):** `lib/features/retail/detail/` and `lib/features/retail/refund/`. Tapping a sale opens `RetailSaleDetailScreen` (items with unit price and returned quantities, subtotal, discount, tax, paid, refunded and net, payment split, customer, seller, store, reference; Print or share, Refund; email and PDF still through the old receipt screen, linked as "More receipt options"). `RetailRefundScreen` calls the same `processReturn` as before. Differences, all tested in `refund_math_test.dart`: the refund is scaled to what was paid, so a discount or tax is no longer ignored and a full return refunds exactly what is left; stock goes back in base units (a returned carton of 12 restores 12; the old screen restored 1); once the return is recorded the screen never offers a retry and lists any item whose stock could not be restored (the old screen showed an error after the refund existed, so a retry refunded twice); remaining quantities come from a fresh copy of the sale. **Server gaps (routes/returns.js, not changed here):** it does not check that returned quantities or the refund amount stay within the sale, and it does not restore stock. The app now enforces both before calling it, but a second till or a scripted call could still over-refund. **Open question:** any role can refund (as before); limit to owners and managers? Store credit is only recorded on the return (no customer balance exists). **Not yet in v2 POS:** pharmacy product merge. The old procurement button was already moved to Inventory, so it is not a POS feature. Payment strings follow the old screen (Cash/Transfer/Card, Mixed + lower-case breakdown); Credit is hidden until confirmed.
- Phase 4b (catalogue-cart): `lib/templates/catalogue_cart/` `CartState` (per business, stock-capped), `CatalogueCartView` (search, categories, loading/empty states, cart bar), one `CheckoutSheet` (review, processing with no double submit, failure with retry, receipt), `ReceiptCard` (perforated) and `DrawnTick`. Tests `catalogue_cart_test.dart`. 

## Checks
```
./tool/check_ui_v2_colors.sh
flutter analyze lib/design lib/business_profiles lib/shared_features test/ui_v2
flutter test test/ui_v2
```

## Credit (Retail)

- Backend (`server/managecare-backend`): `migration_082_customer_credit_ledger.sql` adds `customers.credit_limit` and `customer_ledger` (charge, payment, write_off; one charge per sale). `routes/sales.js` writes the credit charge in the sale's transaction when the request carries `credit_amount` (needs a customer; limit enforced for live sales, not for offline syncs that already happened). `routes/credit.js` (`/api/credit/:businessId`): `room/:customerId` for any member (limit and balance only); everything else owners and managers only (debtors, ledger, payments, write-off, limit).
- App: "On credit" in the checkout sheet shows limit, balance and room, takes an optional cash deposit and a due date, and blocks over-limit sales. Credit sales need a connection (the server checks the limit). Tracker and per-customer ledger are in the POS menu for owners and managers. Maths and tests: `credit_math.dart`, `test/ui_v2/credit_math_test.dart`.
- Not verified: nothing here has been compiled, analysed or run against the database. Run the migration on a copy first.

## Invoices, store credit, session guard

- Retail invoices are saved through `POST /api/invoices/:businessId` (backend `invoices` table) instead of Firestore. The tax percent is no longer stored, only the tax amount, because the table has no column for it.
- Refund "Store credit" is offered only when the sale has a customer who owes at least the refund. It records a ledger payment (method `refund`) and so reduces the debt.
- `SessionRoute` wraps the owner and retail dashboard routes. It shows the unknown-type screen (with "Continue to dashboard") and, for v2 types only, the expired-plan screen. All other states render the old screen unchanged.

## Search and export

- Spotlight search (`features/retail/search/`): the Home search button opens one sheet that searches quick actions, products (name, barcode, category) and customers. Credit appears for owners and managers only. Product opens the edit screen, customer opens the credit ledger for managers or customer tracking otherwise. Ranking is pure Dart (`spotlight_data.dart`, tested).
- Reports export: the share icon in the Reports header builds a CSV (summary, daily, payment methods, stores, top products) with plain numeric amounts, and opens the share sheet. PDF export is still not built.

## Fuel stations (petroleum and gas)

Both types share `lib/features/fuel/`: `fuel_ops.dart` (role-aware operations list), `fuel_home_data.dart`, `fuel_home_view.dart` (pure view) and `fuel_home_screen.dart` (providers, metrics, upload counts). The router's `Routes.gasDashboard` and `Routes.petroleumDashboard` use `UiV2Switch`, which are on by default (narrow with `--dart-define=UI_V2=petroleum,gas`). Gas plants do not get upload review, upload status, bank deposits or cash tracking. Pump operators see pump tools and their declined uploads. Operation screens behind the tiles are still the old ones.

## Bakery

Bakery runs on the same catalogue and cart screens as retail. `lib/business_profiles/bakery_profile.dart` carries its words, accent and quick actions. The shared screens in `lib/features/retail/` now read `activeProfile(context)` (`lib/shared_features/active_profile.dart`) instead of naming retail. In the router, `_catalogueSwitch` gates retail and bakery separately, so `--dart-define=UI_V2=bakery` moves only bakeries. The old bakery dashboard, outlets, resupply, baker performance and procurement screens are unchanged and reached from the v2 menu routes. Bakery-specific v2 screens (resupply, baker assignments, batch freshness) are not built yet.

### Fuel screens behind the tiles (in progress)

Shared pieces live in `lib/features/fuel/widgets/fuel_kit.dart` (header, stat tile, segments, empty state, skeleton, `FuelPage` width cap, `fuelColumns`). Layout rules: content is capped at 720 dp and centred on wide screens, tiles go 2/3/4 columns by width, lists are lazy builders, rows are parsed once when data arrives, and secondary tabs only poll while visible. Colours come from tokens, so light and dark follow the theme.

Done: Fuel sales history (`features/fuel/history/`) and Pump sale (`features/fuel/pump/`: pure `pump_sale_math`, receipt/email `pump_sale_flow`, screen; the payment-method sheet is still the shared old one). Fuel stock (`features/fuel/stock/`: pure `fuel_stock_math`, add and update sheets, screen, history) is done. Upload review (`features/fuel/review/`: pure `upload_review_math`, list screen, full-page review with photos, readings, cash lines and a decision bar) is done. Upload status (`features/fuel/status/`: filter chips with counts, status pills, Reregister) is done. Bank deposits (`features/fuel/deposits/`: totals, history, record sheet) is done. Cash tracking (`features/fuel/cash/`: five reads in parallel, tabs, sheets, CSV export) is done. Pump configuration (`features/fuel/config/`: cards, edit sheet with product chips, duplicate-number check, products loaded before the sheet opens) is done. Still old: pump upload, upload history, upload review, upload status, pump config, bank deposits, cash tracking.

### Fuel: pump daily upload (`features/fuel/upload/`)
- `upload_math.dart` (tested): cash denominations, breakdown restore (map or list), meter volume, expected amount, fingerprint, photo checks.
- `upload_submit.dart`: the old submit pipeline, unchanged in behaviour: double-tap guard, duplicate check and price refresh in parallel, four photo uploads in parallel, offline queue on a photo failure, 5xx or network error, 409 reported as already submitted, other 4xx shown, draft and analog cache cleanup.
- `upload_photos.dart`: camera on phones, file picker on web and Windows, `pump-uploads` folder.
- `fuel_upload_screen.dart`: pump chips, meter readings, shift cash, denomination grid with live total, 2x2 photo tiles with a 0 of 4 counter. Routes `gasPumpUpload` and `petroleumPumpUpload` switch to it under the fuel flag.
- `fuel_offline_uploads_screen.dart`: uploads saved on the device and not yet synced. Shows pump, volumes, paid, photo state; Sync now, tap to edit (re-opens the upload form with its queue id so the entry is replaced), Discard with confirm. Opened from the cloud icon (with a count) on the upload screen.
- `features/fuel/uploads/`: pump upload history. `upload_history_math.dart` (tested) holds pump filter options and matching, sold/expected/paid fallbacks, breakdown text, status and the discrepancy sheet rows (same order and signs as the old sheet). `fuel_upload_history_screen.dart`: pump chips (pump operators must pick one), date range, mismatch flags, 15 s poll only while the page is on top, expandable cards that load photos on open, full-screen photo viewer, Review / Mark disputed / owner Delete. The Disputed uploads page it links to is still the old screen.
- `fuel_disputed_uploads_screen.dart` and `fuel_adjustment_history_screen.dart`: disputed uploads (edit nine figures in a sheet, Save adjustment or Resolve & return; only changed figures are sent, as snake_case columns, per `dispute_math.dart`) and the adjustment audit trail. Reached from the flag icon on upload history.

### Inventory (`features/inventory/`)
- `inventory_list_math.dart` (tested): row view model, status (zero is out; at or under the item's own minimum is low), sort, filters (search uses the old `SearchUtils` rules on name, barcode and SKU), bakery ingredient visibility, export rows follow the active filter, distributor discount validation in the old order.
- `inventory_screen.dart`: v2 of `InventoryListScreen`, routed through `_catalogueSwitch` (retail, then bakery). Search, All/Low/Out chips with counts, category chips, sort sheet, scan, More sheet (alerts, CSV/PDF export, distributor report, assign to store, restaurant menu), per-row sheet (details, edit, distributor discount for owners, resupply for bakery ingredients, delete), delete with a 6 second Undo (inventory and pharmacy drugs, same restore calls), bakery Requests & history and Resupply, Procurement (owner) and Add. **Behaviour change:** the Low chip lists low items only (the old filter also included out-of-stock items); Out has its own chip.
- `inventory_form_math.dart` (tested) and `inventory_form_screen.dart`: one v2 form for add and edit (`Routes.inventoryAdd` and `Routes.inventoryEdit`, both through `_catalogueSwitch`). The add body and edit body are built field for field as the old screens built them; bakery category defaults (unit, shelf life, expiry, emoji), the history entries (created, and updated with a from/to diff), name suggestions as chips, barcode scan, image upload, store picker, sale unit and multiplier, expiry clear. **Differences:** add accepts decimal quantities (the old form read `int.tryParse`, so 2.5 kg saved as 0); the uploaded image URL is now saved in `metadata.imageUrl` (the old form uploaded it and dropped it); validation messages show under each field; the success dialog is the status island.

## Procurement (v2)

`lib/features/inventory/procurement/`: `procurement_math.dart` (pure: product mapping, search and category filter, pharmacy merge, line defaults, batch items, totals, owner email order), `procurement_submit.dart` (the submit pipeline with no BuildContext: store name, batch record, owner email and log) and `procurement_screen.dart`.

Kept from the old screen: access check, ingredient-only mode, pharmacy drugs merged by name, search by name/SKU/barcode with relevance order, category filter, barcode scan, inline stock +1/-1/+10, edit product, card opens product procurements, history, item editing (quantity, unit conversion, bag weight, cost, batch, expiry), confirm step with supplier, invoice, reference image, bakery baker and sales rep, the `pharmacy_` id strip, owner email fallback order, offline notice.

Changes: snackbars and dialogs became the status island and sheets; content is capped at 720 dp; the unit sheet opens when a product is selected, as before; an exact barcode (scan or Enter in search) selects its product; the saved-category preference was never read back, so it is dropped; Edit on pharmacy drugs shows a hint instead of opening a form that could not save them. `Routes.procurement` goes through the retail/bakery switch, then the petroleum/gas switch, because fuel stock opens it too.

### Procurement history (v2)

`procurement_history_screen.dart` (`ProcurementHistoryV2Screen`, `bakery: true` for the bakery view), `product_procurements_screen.dart` and the pure `procurement_history_math.dart` (+ test). Routes `procurementHistory` (retail/bakery, then petroleum/gas) and `bakeryProcurements` (bakery only) are switched.

Kept: search (id and item name; bakery: id, supplier, baker, sales rep, invoice), date range, grouping by day with totals, details, copy CSV, PDF export, per-product purchase list with batch details.

Changes, all bug fixes: a range ending on a day now includes that whole day; every export uses the filtered list (the old "Download CSV" built a PDF from the unfiltered list); "Share CSV file" writes a real CSV in both views; the bakery per-kg cost divided only the fallback, not the price (`a ?? 0.0 / w`), so bag lines showed the bag price; now kg lines show the stored per-kg cost and bag lines divide by the weight when it is known. The list refreshes every 15 s only while the screen is on top; the product view refreshes by pulling down.

### Inventory alerts and low stock (v2)

`features/inventory/inventory_alerts_screen.dart` (reached from the v2 inventory More sheet) and `low_stock_screen.dart` (`Routes.lowStockProducts`, retail/bakery then petroleum/gas), with pure helpers and tests. Alerts keep the summary, All/Critical/Warning, reorder and acknowledge; a minimum of zero no longer shows Infinity%. Low stock keeps the 1-100 threshold, health statistics, per-product details and the bakery Freshness Tracker; the list reloads when the slider is released, not on every tick. Edit product and Reorder were "coming soon" stubs; Edit opens the product form and Reorder posts to `/api/reorders/{businessId}` with a quantity you confirm. The old screen's unused expiry mode is not carried over; the Freshness Tracker covers it.

### Expiry tracker (v2)

`features/inventory/expiry_screen.dart` and `expiry_math.dart` (+ test), on `Routes.expiryTracker` through the stock switch. Same service and bands (expired, today, 7 and 30 days), search over product, category, unit, batch and source. Severity colours come from tokens instead of fixed pastel palettes.

### Product details (v2)

`features/inventory/product_details_screen.dart` and `product_details_math.dart` (+ test); `Routes.productDetails` through the stock switch. Overview, Sales (date range, totals, records, CSV export) and Procurement (totals and purchases) are kept, as is the pharmacy drug page. Sales and procurement are fetched once each, when their tab opens (the old screen fetched sales three times). The sales list is lazy.

Changes: the favourite and "Add to cart" buttons only showed a message, so they are gone; Edit opens the product form (it only went back before). A sales range ending on a day now includes that whole day. Revenue per line uses total, then amount, then quantity x unit price (the old fallback was the unit price alone). Profit margin no longer divides by a zero price. The procurement tab refreshes when reopened instead of polling.

### Bakery resupply and requests (v2)

`features/inventory/bakery/`: `resupply_screen.dart`, `workflow_screen.dart`, `item_picker.dart` (searchable item sheet) and the pure `resupply_math.dart` and `workflow_math.dart` (+ tests). `Routes.bakeryResupply` is switched for bakery; the v2 inventory screen opens the v2 requests screen.

Kept: ingredient-only list, search by name or SKU, cart, baker choice (bakers and pastry staff), expected and actual output, notes, the baker's last six assignments, send for approval; requests with Pending, History and Spoilage, approve or reject for owners and managers, edit a pending resupply, report spoilage with the five reasons.

Changes: the cart check now counts what is already in the cart (adding 6 then 5 against 10 on hand used to pass); the cart, baker and output fields moved to a "Review & assign" sheet so the list is no longer squeezed by a long form; item pickers are searchable sheets instead of dropdowns; double taps on approve/reject are ignored while a request is in flight.

### Width cap on retail screens

`AmbientBackground` takes `maxContentWidth`; the nine retail screens (home, POS, stock, history, sale detail, refund, credit, customer ledger, reports) pass 720, so on tablets and the web the ground fills the window and the content stays centred at 720 dp, as on the fuel and inventory screens.

### Payment method sheet (shared)

`presentation/shared/payment_method_sheet.dart` is restyled with the design system (it is shared by retail, fuel and the old gas screens) and its split rules moved to `payment_split.dart` (+ test). Same result strings, so callers are unchanged. New: a live "left to allocate / over the total" line for split payments, comma-friendly amounts, errors shown inside the sheet (a snackbar was hidden behind it), and the keyboard no longer covers the confirm button. The cashier is still required but, as before, is not part of the returned value.

## Petroleum badge bar and accountability
- `lib/features/fuel/badge/`: `badge_math.dart` (tested in `test/ui_v2/badge_math_test.dart`), `badge_bar.dart` (`PetroleumBadgeBar`), `badge_accountability_screen.dart`.
- The old `PetroleumBadgeContextBar` and `PetroleumBadgeAccountabilityScreen` are now thin wrappers, so every gas and fuel screen picks up the new look without call-site changes.
- Behaviour kept: petroleum-only visibility, All badges + per-badge selection, tank dip and deposit allocation (now sheets, with status-island feedback), 720 dp cap.

## App admin top menu and Sub Admin
- The app admin bottom tab bar is now a top bar with a menu button that drops an open menu of sections (2/3/4 columns by width). Only the open page is built, as before. Code: `lib/app_admin/admin_top_menu.dart`, `admin_destinations.dart`.
- New internal-worker role **Sub Admin** (`role_key = sub_admin`, chosen in Admin > Workers). It logs in through the existing worker login and lands on `SubAdminDashboardScreen`, whose menu holds only **Daily WhatsApp** (per-business WhatsApp daily summary and send daily report), Change password and Log out.
- Backend (`routes/admin.js`): the admin gate now lets active internal workers reach only their documented self routes (`/internal-workers/me`, `/me/password`, `/work-items/mine`, `/work-items/:id/worker-status`); a sub admin also gets read-only `GET /sub-admin/businesses`, `GET /businesses/:id` and `GET /businesses/:id/daily-sales`. Everything else stays platform-admin only.
- Note: `GET /businesses/:id` returns the full business row (needed for the WhatsApp send, which reads the business WhatsApp settings), so a sub admin can read that data.
- Tests: `test/app_admin/daily_whatsapp_math_test.dart`.

## Retail add and edit product (v2)
- `RetailProductFormScreen` (`lib/features/retail/stock/product_form_screen.dart`, rules in `product_form_math.dart`, tested in `test/ui_v2/retail_product_form_math_test.dart`) replaces `AddProductScreen` for retail and bakery on v2. It saves through `RetailProvider.addProduct/updateProduct` as before and keeps every field: price, cost, wholesale, distributor price and discount, sale unit and multiplier, expiry, batch, image, barcode, store (required for retail), bakery category defaults, product-limit and no-store prompts.
- `Routes.retailAddProduct`, the stock list add/edit and the search sheet edit now open it. The legacy screen is still used by the old product management and owner procurement screens.
- The POS pharmacy merge needs no v2 work: the retail v2 POS only runs for the `retail` business type, and pharmacy drugs were only ever merged for pharmacy businesses, which keep their own POS.

## Retail stores and suppliers (v2)
- `RetailStoresScreen` and `RetailSuppliersScreen` (`lib/features/retail/stores/`, rules in `stores_math.dart`, tests in `test/ui_v2/retail_stores_math_test.dart`) replace Multi-Store and Suppliers for retail and bakery on v2. Add, edit and delete stores keep the tier 1 one-store limit; forms are sheets, feedback is the status island.
- Suppliers still have no backend (see `RetailProvider.addSupplier`): the v2 screen lists and adds. The old Delete menu only showed a "Supplier deleted" message without deleting anything, so it was not carried over.

## Retail customers (v2)
- `RetailCustomerListScreen` and `RetailAddCustomerScreen` (`lib/features/retail/customers/`) replace the customer list and add screens for retail and bakery on v2. Rules in `customer_math.dart`, offline-capable save in `customer_save.dart` (backend first, local copy, sync queue when there was no remote id, same as before). Tests: `test/ui_v2/retail_customer_math_test.dart`.
- `RetailCustomerDetailsScreen` replaces customer details for retail and bakery. It shows profile and purchase stats, contact fields, purchase history, and supports edit, delete, refresh, and starting a sale for the selected customer. It reuses the existing repository, provider, and legacy edit form, leaving schemas unchanged. Other types continue using the legacy customer details screen. Loyalty, the inventory report, printer settings, notifications, and subscription remain on the old look.

## v2 on by default
`UiV2` now defaults to `all` when no `UI_V2` define is given, so the v2 screens start right from login for every migrated type. Unmigrated types stay legacy. `UI_V2=off` (or `none`) is the rollback. Tests: `test/ui_v2/ui_v2_flag_test.dart`.

## News and messages (admin) and the dashboard carousel
- Admin: a new **News & Messages** section in the admin menu. The admin writes a title and message, picks a type (News, Message, Offer, Alert, Maintenance), who sees it (everyone or chosen business types), how long it stays (30 minutes up to 30 days, a picked end date, or until the admin ends it), when it starts (now or scheduled) and whether it is pinned. A live preview shows the exact slide. Each item can be edited, given more time (+1 hour, +1 day, +7 days; an expired one is run again from now), ended now, or deleted.
- Dashboards: `AnnouncementCarousel` (`lib/features/announcements/`) sits under the header of the retail, bakery, petroleum and gas v2 homes. Swipeable slides with a parallax icon, a progress pill that auto-advances every 6 seconds (touch pauses it, reduced motion and covered screens stop it), a close button that remembers the dismissal on the device, and it takes no space when nothing is live.
- Lasting time is enforced twice: the server only returns what is live, and the carousel sets a timer for the next expiry on the server's clock (so a wrong device clock does not matter), so a slide leaves at the moment it runs out. It refreshes every 5 minutes while visible and when the app resumes.
- Backend: run `migration_083_app_announcements.sql`. Routes: `GET /api/announcements/active?businessType=` (any signed-in user), and under `/api/admin/announcements` (platform admin only): list, create, update, `/:id/extend`, `/:id/end`, delete. Sub admins cannot reach them.
- Tests: `test/ui_v2/announcement_math_test.dart`.

## Login now lands on the v2 home
- Before: login went to `Routes.ownerDashboard`, which always showed the old generic owner dashboard, and the "open industry dashboard" tiles in it pushed the old retail, bakery and fuel dashboards directly, so the v2 homes were only reachable by their own routes.
- Now: `Routes.ownerDashboard` resolves through `_ownerHome()` in the router. Retail and bakery open `RetailShell`, petroleum and gas open `FuelHomeScreen`, and every other business type keeps the old owner dashboard. The old dashboard's industry tiles now go through the retail, bakery, gas and petroleum routes, so they pick v2 too. `UI_V2=off` still rolls everything back.
- The old owner dashboard also carried switch business, add business, workers, settings, profile, subscription and log out. The v2 homes now have an **Account** button in the header (`lib/shared_features/session/owner_account_menu.dart`) with all of them, so nothing is lost by landing on v2.
- Not yet on v2: the other business types' owner dashboards (pharmacy, restaurant, hotel, salon, gym, auto, agriculture, drink and bar, apartment, real estate, wholesale) and the generic multi-business owner view.

## Generic owner home (remaining business types)

Types without their own v2 profile (pharmacy, restaurant, hotel, salon, gym, auto, agriculture, drink, apartment, real estate, wholesale) now land on `lib/features/owner/owner_home_screen.dart` after login: v2 header with notifications and Account menu, news carousel, plan card, tile search and a responsive tile grid. Tiles come from `ownerQuickActions(type)`, the same list the old dashboard used, so every destination is kept. No per-type KPI yet. `UI_V2=off` returns to the old dashboard. Business switching from the account menu now mirrors the old flow (`switchOwnerBusiness`).

## Login and register (v2)

`lib/features/auth/v2/` holds the v2 sign-in and create-account screens (`LoginV2View`, `RegisterV2View`, shared `AuthShell`). The old `LoginScreen`/`RegisterScreen` keep all sign-in, worker login, subscription checks, routing and registration logic and only swap their `build` to the v2 view; `UI_V2=off` brings the old look back. Validation rules are the old ones, extracted to `auth_math.dart` (tested in `test/ui_v2/auth_math_test.dart`). Errors show under the fields. The seven-tap hidden admin entry on the brand mark is kept. `ManageField` gained `obscureText`, `suffix`, `errorText`, `textInputAction`, `autofillHints`, `textCapitalization`. Forgot-password still uses the old look.

## Retail and bakery: all tools on the home

Audit of the four v2 homes against the old dashboards: the fuel homes (petroleum, gas) already list every old tool through `fuelOperations`. The retail and bakery home had only four quick actions, so procurement, suppliers, stores, expiry/freshness, low stock, inventory report, expenses, workers, attendance, printer and customer care were unreachable from it. `lib/features/retail/home/retail_tools.dart` now lists them in five groups (Sell, Stock, Buy, Reports & money, Team & setup) with a search box in an "All tools" section at the bottom of the home. Bakeries get their own names (Bakery POS, Outlets, Freshness tracker, Ingredient suppliers) and the bakery-only tools: record resupply, bakery procurements, baker performance, distributor sales. Tests: `test/ui_v2/retail_tools_test.dart`.

### Access rules on the retail and bakery home

`RetailAccess` (in `retail_tools.dart`) carries the old dashboard's rules: owner, admin, sub admin and manager open everything; anyone else is decided by role and the permissions the admin set (sales, sales history/analytics, refund, inventory, procurement, reports, expenses, staff, attendance). Stores and printer settings stay full-access only. A tool the person cannot open is shown dimmed with a lock and tapping it says to ask the admin, as before. The same rules guard the quick actions, the Sales/Stock/Reports tabs and the New sale button, and the Account menu hides Add a business and Subscription from non-owners and Workers from anyone without staff access. Tests in `test/ui_v2/retail_tools_test.dart`. The generic owner home (other business types) is owner-only, like the old owner dashboard, and is not gated per tool.

## Customer details (v2)

`CustomerDetailsView` (`lib/features/retail/customers/`) draws the customer page for business types on v2: header with initials and status, orders / total spent / points, Start a sale, tap-to-copy contacts, and the purchase history newest first with the average sale. `CustomerDetailsScreen` keeps loading, local caching, editing, deleting and starting a sale, and swaps its `build` when `UiV2.enabledFor(type)`; pull down to refresh. Access: edit and Start a sale need sales access; delete needs refund/delete access (owner, admin, manager), otherwise the buttons are hidden. Editing still opens the old edit form. Rules in `customer_details_math.dart`, tests in `test/ui_v2/customer_details_math_test.dart`.

## Sales screen: grid / list and live stock

The catalogue in the sales screen (`CatalogueCartView`, used by retail and bakery) has a List / Grid switch beside the search field; the choice is remembered on the device. Each item, in both layouts, shows how many are still free after the current cart (stock on hand minus the cart's quantity, wholesale units counted by their stock multiplier): it counts down as items are added and back up when removed, turns amber under 10 and red at none ("None left", or "Sold out" when there was no stock to begin with). Stock on hand itself still changes only at checkout. Rules in `lib/templates/catalogue_cart/stock_math.dart`, tests in `test/ui_v2/catalogue_stock_math_test.dart`.

## Complete sale sheet: store and payment pickers

Stores and payment methods no longer share one chip style. Each group has a caption ("Sell from", "Pay with"). Stores are pills with a shop icon and a tick on the chosen one; payment methods are equal-width tiles with an icon over the name (cash, transfer, card, credit, split), the chosen one filled with the accent. Only the picker widgets changed; selection, credit lookup and split logic are as before.

Credit is now offered in the retail and bakery sale sheet (it was missing from the methods list, although the sheet and the sale completion already handled it: pick a customer, the limit is checked, optional deposit and due date). The Retail / Wholesale switch on a cart line is a joined segmented control, and the credit due-date options are pills with a calendar icon.
