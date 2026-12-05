import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/retail_provider.dart';
import '../../../shared_features/active_profile.dart';
import 'stores_math.dart';

/// Suppliers of a retail business: list and add. (Suppliers have no backend
/// yet, so edit and delete were never real; the old fake delete is gone.)
class RetailSuppliersScreen extends StatelessWidget {
  const RetailSuppliersScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final provider = context.read<RetailProvider>();
    final name = TextEditingController();
    final contact = TextEditingController();
    final email = TextEditingController();
    final address = TextEditingController();
    final errors = <String, String>{};
    final saved = await showManageSheet<bool>(
      context,
      title: 'Add supplier',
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
          f('name', 'Supplier name', name),
          f('contact', 'Phone', contact, type: TextInputType.phone),
          f('email', 'Email', email, type: TextInputType.emailAddress),
          f('address', 'Address (optional)', address),
          const SizedBox(height: AppTokens.s8),
          TactilePressable(
            onTap: () async {
              final e = validateSupplier(name: name.text, contact: contact.text, email: email.text);
              if (e.isNotEmpty) {
                setS(() => errors..clear()..addAll(e));
                return;
              }
              try {
                await provider.addSupplier(Supplier(id: '', name: name.text.trim(), contact: contact.text.trim(), email: email.text.trim(), address: orNull(address.text)));
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              } catch (err) {
                if (context.mounted) notify(context, 'Could not add supplier', subtitle: '$err', tone: IslandTone.warn);
              }
            },
            semanticLabel: 'Save supplier',
            child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: t.brand, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Save', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
          ),
        ]);
      }),
    );
    name.dispose();
    contact.dispose();
    email.dispose();
    address.dispose();
    if (saved == true && context.mounted) notify(context, 'Supplier added', badge: 'SAVED');
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final suppliers = context.watch<RetailProvider>().suppliers;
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
                Expanded(child: Text('Suppliers', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ManageIconButton(tooltip: 'Add supplier', icon: Icon(Icons.add_rounded, color: t.ink), onPressed: () => _add(context)),
              ]),
            ),
            Expanded(
              child: suppliers.isEmpty
                  ? Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.business_outlined, size: 48, color: t.inkFaint),
                      const SizedBox(height: AppTokens.s12),
                      Text('No suppliers yet', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                      const SizedBox(height: AppTokens.s4),
                      Text('Add your first supplier', style: AppType.sans(size: 13, color: t.inkMuted)),
                      const SizedBox(height: AppTokens.s12),
                      ManageChip(label: 'Add supplier', icon: Icons.add_rounded, on: true, accent: accent, onTap: () => _add(context)),
                    ])))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s32),
                      itemCount: suppliers.length,
                      itemBuilder: (context, i) {
                        final s = suppliers[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppTokens.s8),
                          child: StaggerIn(
                            index: i,
                            child: ManageCard(
                              padding: const EdgeInsets.all(AppTokens.s16),
                              child: Row(children: [
                                CircleAvatar(radius: 20, backgroundColor: AppTokens.tint(accent, amount: 0.18), child: Text(initialOf(s.name), style: AppType.sans(size: 15, weight: FontWeight.w800, color: accent))),
                                const SizedBox(width: AppTokens.s12),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                                  Text('Phone: ${s.contact}', style: AppType.sans(size: 12, color: t.inkMuted)),
                                  Text('Email: ${s.email}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
                                ])),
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
