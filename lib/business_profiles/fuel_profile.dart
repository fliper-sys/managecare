import 'package:flutter/material.dart';

import 'business_profile.dart';

const _fuelTerms = Terms(
  sale: 'Pump sale',
  newSale: 'New pump sale',
  item: 'Fuel',
  items: 'Fuel',
  customer: 'Customer',
  completeCta: 'Record sale',
  doneTitle: 'Pump sale recorded',
  walkIn: 'Walk-in',
);

/// Wave 2: Petroleum station (pump sales, uploads and review, cash tracking).
const BusinessProfile petroleumProfile = BusinessProfile(
  id: 'petroleum',
  label: 'Petrol Station',
  accent: Color(0xFFEA580C),
  planFamily: PlanFamily.fuel,
  template: ScreenTemplate.specialised,
  terms: _fuelTerms,
  kpiLabel: 'Pump sales',
  kpiDeltaLabel: 'today',
  quickActions: [
    QuickAction(id: 'pump_sale', label: 'Pump sale', icon: Icons.local_gas_station, target: QuickActionTarget.newSale),
    QuickAction(id: 'fuel_stock', label: 'Fuel stock', icon: Icons.inventory_2_outlined, target: QuickActionTarget.stockCount),
    QuickAction(id: 'history', label: 'History', icon: Icons.history, target: QuickActionTarget.workFeed),
    QuickAction(id: 'reports', label: 'Reports', icon: Icons.bar_chart, target: QuickActionTarget.reports),
  ],
  workTabLabel: 'Uploads',
  workTitle: 'Pump uploads',
  workFilters: ['All', 'Pending', 'Declined'],
  capabilities: {Capability.offlineSales, Capability.suppliers},
  wave: 2,
);

/// Wave 2: Gas plant. Shares the fuel screens with petroleum, without the
/// upload review and cash tracking tools.
const BusinessProfile gasProfile = BusinessProfile(
  id: 'gas',
  label: 'Gas Plant',
  accent: Color(0xFF0891B2),
  planFamily: PlanFamily.fuel,
  template: ScreenTemplate.specialised,
  terms: _fuelTerms,
  kpiLabel: 'Gas sales',
  kpiDeltaLabel: 'today',
  quickActions: [
    QuickAction(id: 'pump_sale', label: 'Pump sale', icon: Icons.local_gas_station, target: QuickActionTarget.newSale),
    QuickAction(id: 'fuel_stock', label: 'Gas stock', icon: Icons.inventory_2_outlined, target: QuickActionTarget.stockCount),
    QuickAction(id: 'history', label: 'History', icon: Icons.history, target: QuickActionTarget.workFeed),
    QuickAction(id: 'reports', label: 'Reports', icon: Icons.bar_chart, target: QuickActionTarget.reports),
  ],
  workTabLabel: 'Uploads',
  workTitle: 'Pump uploads',
  workFilters: ['All', 'Pending', 'Declined'],
  capabilities: {Capability.offlineSales, Capability.suppliers},
  wave: 2,
);
