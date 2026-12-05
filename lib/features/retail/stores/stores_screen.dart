import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../shared_features/active_profile.dart';
import 'stores_math.dart';

/// Stores of a retail business: list, add, edit and delete. Tier 1 is limited
/// to one store, as before.
class RetailStoresScreen extends StatelessWidget {
  const RetailStoresScreen({super.key});

  Future<void> _edit(BuildContext context, {StoreLocation? store}) async {
    final provider = context.read<RetailProvider>();
    final tier = context.read<BusinessProvider>().currentBusiness?.subscriptionTier;
    if (store == null && storeLimitReached(tier, provider.stores.length)) {
      notify(context, storeLimitMessage, tone: IslandTone.warn);
      return;
    }
    final name = TextEditingController(text: store?.name ?? '');
    final location = TextEditingController(text: store?.location ?? '');
    final address = TextEditingController(text: store?.address ?? '');
    final phone = TextEditingController(text: store?.phone ?? '');
    final errors = <String, String>{};
    final saved = await showManageSheet<bool>(
      context,
      title: store == null ? 'Add store' : 'Edit store',
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final t = AppTokens.of(ctx);
        Widget f(String key, String label, TextEditingController c, {TextInputType? type}) => Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ManageField(controller: c, label: label, accent: t.brand, keyboardType: type, onChanged: (_) {
                  if (errors.remove(key) != null) setS(() {});
                }),
                if (errors[key] != null) Padding(padding: const EdgeInsets.only(top: 4, left: 4), child: Text(errors[key]!, style: AppType.sans(size: 12, color: t.danger))),
              ]),
            );
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          f('name', 'Store name', name),
          f('location', 'Location', location),
          f('address', 'Address (optional)', address),
          f('phone', 'Phone (optional)', phone, type: TextInputType.phone),
          const SizedBox(height: AppTokens.s8),
          TactilePressable(
            onTap: () async {
              final e = validateStore(name: name.text, location: location.text);
              if (e.isNotEmpty) {
                setS(() => errors..clear()..addAll(e));
                return;
              }
              try {
                if (store == null) {
                  await provider.addStore(name: name.text.trim(), location: location.text.trim(), address: orNull(address.text), phone: orNull(phone.text));
                } else {
                  await provider.updateStore(store.id, name: name.text.trim(), location: location.text.trim(), address: orNull(address.text), phone: orNull(phone.text));
                }
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              } catch (err) {
                if (context.mounted) notify(context, 'Failed to save store', subtitle: '$err', tone: IslandTone.warn);
              }
            },
            semanticLabel: 'Save store',
            child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: t.brand, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Save', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
          ),
        ]);
      }),
    );
    name.dispose();
    location.dispose();
    address.dispose();
    phone.dispose();
    if (saved == true && context.mounted) notify(context, 'Store saved', badge: 'SAVED');
  }

  Future<void> _delete(BuildContext context, StoreLocation s) async {
    final provider = context.read<RetailProvider>();
    final ok = await showManageDialog<bool>(
      context,
      title: 'Delete store',
      message: 'Delete "${s.name}"? This will not delete inventory but will remove the store reference.',
      actions: const [DialogAction('Cancel', false), DialogAction('Delete', true, destructive: true)],
    );
    if (ok != true) return;
    try {
      await provider.deleteStore(s.id);
      if (context.mounted) notify(context, 'Store deleted', subtitle: s.name);
    } catch (e) {
      if (context.mounted) notify(context, 'Could not delete store', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final stores = context.watch<RetailProvider>().stores;
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        maxContentWidth: 720,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                Expanded(child: Text('Stores', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ManageIconButton(tooltip: 'Add store', icon: Icon(Icons.add_rounded, color: t.ink), onPressed: () => _edit(context)),
              ]),
            ),
            Expanded(
              child: stores.isEmpty
                  ? Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.storefront_outlined, size: 48, color: t.inkFaint),
                      const SizedBox(height: AppTokens.s12),
                      Text('No stores yet', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                      const SizedBox(height: AppTokens.s12),
                      ManageChip(label: 'Add store', icon: Icons.add_rounded, on: true, accent: accent, onTap: () => _edit(context)),
                    ])))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s32),
                      itemCount: stores.length,
                      itemBuilder: (context, i) {
                        final s = stores[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppTokens.s8),
                          child: StaggerIn(
                            index: i,
                            child: ManageCard(
                              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s4, AppTokens.s12),
                              child: Row(children: [
                                Icon(Icons.storefront_outlined, color: accent),
                                const SizedBox(width: AppTokens.s12),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                                  Text(s.location, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
                                ])),
                                ManageIconButton(tooltip: 'Edit store', icon: Icon(Icons.edit_outlined, color: t.ink), onPressed: () => _edit(context, store: s)),
                                ManageIconButton(tooltip: 'Delete store', icon: Icon(Icons.delete_outline_rounded, color: t.danger), onPressed: () => _delete(context, s)),
                              ]),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
