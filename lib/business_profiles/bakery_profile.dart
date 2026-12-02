import 'package:flutter/material.dart';

import 'business_profile.dart';

/// Wave 2: Bakery. Same catalogue and cart template as retail; the words and
/// quick actions change, and procurement and baker tools sit behind the menu.
const BusinessProfile bakeryProfile = BusinessProfile(
  id: 'bakery',
  label: 'Bakery',
  accent: Color(0xFFD97706),
  planFamily: PlanFamily.standard,
  template: ScreenTemplate.catalogueCart,
  terms: Terms(
    sale: 'Sale',
    newSale: 'New sale',
    item: 'Item',
    items: 'Items',
    customer: 'Customer',
    completeCta: 'Complete sale',
    doneTitle: 'Sale recorded',
    walkIn: 'Walk-in',
  ),
  kpiLabel: 'Today’s sales',
  kpiDeltaLabel: 'vs yesterday',
  quickActions: [
    QuickAction(id: 'quick_sale', label: 'Quick sale', icon: Icons.bolt, target: QuickActionTarget.newSale),
    QuickAction(id: 'add_item', label: 'Add item', icon: Icons.bakery_dining_outlined, target: QuickActionTarget.addItem),
    QuickAction(id: 'stock_count', label: 'Fresh stock', icon: Icons.checklist, target: QuickActionTarget.stockCount),
    QuickAction(id: 'reports', label: 'Reports', icon: Icons.bar_chart, target: QuickActionTarget.reports),
  ],
  workTabLabel: 'Stock',
  workTitle: 'Stock and batches',
  workFilters: ['All', 'Today', 'Low batches'],
  capabilities: {
    Capability.multiStore,
    Capability.suppliers,
    Capability.barcodeScan,
    Capability.offlineSales,
    Capability.invoicing,
    Capability.expiryTracking,
  },
  wave: 2,
);
