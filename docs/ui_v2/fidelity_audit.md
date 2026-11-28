# Fidelity audit (static), 15 Nov 2026, branch head `68980c3`

Scope: the code on `redesign-v2`, read against the flagship demo checklist in `design_target.md`.
**Not measured:** how it looks or feels on a device, frame rate, blur cost, side-by-side with the demo.
No Flutter SDK was available, so nothing has been rendered. Scores are an estimate from the code.

## Scorecard
| Area | Score | Evidence |
|---|---|---|
| Foundations (tokens, fonts, radii, curves, contrast) | 9/10 | All table rows done; fonts bundled; contrast checked for the token pairs. Not seen on screen. |
| Demo elements built | 15 of 17 rows done | Spotlight search and Reports not built. |
| Demo elements actually on screens | 12 of 15 signature pieces | Never shown on any screen: `PillTabBar` (and `GlassSurface`, which only it uses) and `StatusIsland`. |
| Same feel across the screens | Home 8, Plan 8, Receipt 8, Switcher 7, POS 6, History 6 (of 10) | Hero, swipe rows, quick actions and plan card exist only on Retail home. POS and History use cards, chips and skeletons but not the hero feel. |
| Material leakage (default look) | 5/10 (SnackBars since removed, see Progress) | POS: 12 SnackBars, 6 IconButtons, 2 default page routes. History: 3 SnackBars, 1 AlertDialog, default date picker, 2 default spinners. Price editor: AlertDialog. 9 TextFields on default Material shape with local colours. |
| Animation coverage vs demo | 10 of 16 | See list below. |
| Reduced motion | 6/10 | Honoured in stagger, skeleton, tick, tilt, glass. No reduced-motion check in odometer, sparkline, swipe, press, pill tab bar, island. |
| Accessibility | 7/10 | 29 semantic labels, controls 44 px or more. Gaps: price tap target in catalogue row is 32 px high; header icon buttons use default ink, not the tactile press. |

## Animation inventory
In the app and visible on screen: press scale, staggered entrance, skeleton shimmer, hero tilt, counting
figure, self-drawing sparkline, swipe rows, drawn tick on the receipt, sheet and phase cross-fade.

Built but never shown: Dynamic Island pill, sliding tab pill.

Missing against the demo: cart stepper pop, add-to-cart feedback, cart bar slide in and out, totals that
roll when they change (cart bar, checkout total, history stats), list row add and remove, page transition
between screens, chip pop.

## Fix order (largest gain first)
1. Fire `StatusIsland` for sale recorded, offline saved, synced and failed, replacing the 15 SnackBars.
2. Use `OdometerText` for cart total, checkout total and history stats.
3. Stepper pop, cart bar enter and exit, add feedback.
4. Styled input fields, date range and confirm dialogs (one `ManageField`, one `ManageDialog`).
5. A v2 page route with the demo's curve, replacing `MaterialPageRoute` in v2 screens.
6. Tab bar shell with `PillTabBar` (needs approval: it changes app navigation).
7. Reduced-motion checks in the six components; 44 px price target; tactile header buttons.
8. Device pass: low-end Android, light and dark, blur cost, side-by-side with the demo.


## Progress (static, still not run on a device)
- Fix 1 done: all 15 SnackBars in the v2 Retail screens now go through `notify()` (`lib/design/notify.dart`),
  which shows the status island. Warnings (out of stock, bad barcode, failed delete, failed email) use the
  warn tone and stay a little longer.
- Fix 2 done: `OdometerText` now rolls from the figure it was showing. Used for the cart bar total, checkout
  total, receipt total and history stats.
- Fix 3 mostly done: cart bar slides in and out, the add button swaps to the stepper with a scale, and the
  quantity pops on each change. Chip pop and list row add/remove are still missing.
- Found and fixed: `retail_pos_screen.dart` held three stacked copies of `_PosBodyState` (from an earlier
  editing slip, present in the last pushed commit) and would not have compiled. Rebuilt as one class.
  `test/ui_v2/source_sanity_test.dart` now fails if a v2 file declares a class twice or has unbalanced brackets.
- Fix 4 done: `ManageField` (raised fill, accent focus ring that eases in, mono for amounts) replaces all 9
  default TextFields; `showManageDialog` replaces both AlertDialogs (delete sale, price editor); the date range
  picker takes the token colours. Cart and POS dialogs are tactile, 48 dp buttons.
- Fix 5 done: `v2Route` (fade, small rise, previous page eases back) replaces every MaterialPageRoute in the
  v2 Retail screens. Legacy screens opened from v2 (refund form, customer tracking) now enter with it too.
- Still open: PillTabBar shell (needs approval), reduced-motion checks in six components, 44 px price target,
  tactile header buttons, device pass.
- Fix 7 done: `ManageIconButton` (spring press, 48 dp, tooltip as screen reader label) replaces all 9 IconButtons
  in the v2 Retail screens; the catalogue price edit target is 44 dp high. The reduced-motion gap listed
  earlier was out of date: every animated component already uses `Motion.scaled`, and the new ones do too.
  Open: the POS header has six 48 dp buttons, tight on a 360 dp phone (title now ellipsises); consider moving
  refresh and handheld mode into the scan control.
- Fix 6 done (approved): `RetailShell` puts the demo's `PillTabBar` on retail v2. Home and Sales are tabs
  (kept alive once opened); the raised centre button opens the POS; Stock and Reports open the existing screens
  and do not change the tab. Back from Sales returns to Home first. `RetailHistoryScreen(embedded: true)`
  hides its back button. The retail dashboard route now builds the shell under `UiV2Switch`, so other business
  types and the old app are unchanged. `PillTabBar`, `GlassSurface` are now on a screen (14 of 15 signature
  pieces; only the island fires from code paths, not a fixed screen).
  Not checked: bottom inset on a real device, blur cost of the glass bar on low-end Android.
- POS header: back, scan, and a More menu (refresh, handheld mode, sales history, customer tracking) through the
  new `showActionSheet`. Fixes the six-button crowding on 360 dp phones.
- Stock on v2: `RetailStockScreen` (search, All/Low/Out chips with counts, category chips, pull to refresh,
  skeleton, empty states, edit via the existing form, delete with confirm and island). It is the Stock tab of
  the shell and the target of the products route under `UiV2Switch`. Logic is in `stock_filter.dart` with tests.
  Behaviour change: an item at zero now shows Out of stock (the old screen tested "below 10" first and never
  showed it). Add and edit still use the existing `AddProductScreen`.
- New shared piece `ManageChip`. `_Chip` (history) and `_CatChip` (catalogue) are duplicates of it and should
  be swapped over in a tidy-up.
- Reports on v2: `RetailReportsScreen` (periods Today, 7 days, This month, custom dates; hero total with
  change against the previous period of the same length, daily line, count and average; breakdown by payment
  method, store, and top products). It is the fourth tab and the target of the store-reports route under
  `UiV2Switch`. Maths is in `report_data.dart` with tests. Limits: counts completed sales only (as the home
  does); top products appear only if the sales rows carry items; PDF/CSV export stays on the old reports
  provider and is not on this screen yet; the old per-store report is covered by the Stores breakdown.
- Bugs of mine fixed on the way: `retail_shell.dart` (pushed in 0fe6157 and 131c152) contained `_ShellBody`
  twice from a slicing slip, so it would not have compiled; rebuilt. The price editor disposed its text
  controller while the dialog was still animating out; now disposed after the animation.
- Sale detail and refund on v2: `ManageStepper` (new shared stepper), `RetailSaleDetailScreen`,
  `RetailRefundScreen`; the history list opens the detail and refunds through the new screen, and print/share
  is one shared function (`showSaleReceiptSheet`). Old `ReceiptDetailScreen` remains for email and PDF.
