import 'package:flutter/material.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../shared_features/active_profile.dart';
import 'workflow_math.dart';

/// A searchable list of inventory items in a sheet; returns the chosen item.
Future<Map<String, dynamic>?> pickInventoryItem(BuildContext context, List<Map<String, dynamic>> items, {String title = 'Inventory item'}) {
  return showManageSheet<Map<String, dynamic>>(context, title: title, builder: (_) => _Picker(items: items));
}

class _Picker extends StatefulWidget {
  const _Picker({required this.items});
  final List<Map<String, dynamic>> items;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final shown = pickable(widget.items, _q);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ManageField(accent: accent, hint: 'Search name or SKU', prefixIcon: Icons.search_rounded, onChanged: (v) => setState(() => _q = v)),
      const SizedBox(height: AppTokens.s8),
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.45),
        child: shown.isEmpty
            ? Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Text('Nothing matches', style: AppType.sans(size: 14, color: t.inkMuted)))
            : ListView.builder(
                shrinkWrap: true,
                itemCount: shown.length,
                itemBuilder: (_, i) {
                  final it = shown[i];
                  return TactilePressable(
                    onTap: () => Navigator.of(context).pop(it),
                    semanticLabel: (it['name'] ?? 'Unnamed').toString(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppTokens.s12),
                      child: Row(children: [
                        Expanded(child: Text((it['name'] ?? 'Unnamed').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w600, color: t.ink))),
                        if ((it['sku'] ?? '').toString().isNotEmpty) Text('${it['sku']}', style: AppType.mono(size: 12, color: t.inkMuted)),
                      ]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}
