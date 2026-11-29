import 'package:flutter/material.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/naira_input_formatter.dart';
import 'credit_math.dart';

enum EntryKind { payment, writeOff }

class EntryResult {
  const EntryResult(this.amount, this.method, this.note);
  final double amount;
  final String method;
  final String? note;
}

/// Asks for a repayment or a write-off. Returns null when dismissed.
Future<EntryResult?> showCreditEntrySheet(BuildContext context, {required EntryKind kind, required double owed, required Color accent}) {
  return showManageSheet<EntryResult>(
    context,
    title: kind == EntryKind.payment ? 'Record payment' : 'Write off debt',
    builder: (_) => _EntrySheet(kind: kind, owed: owed, accent: accent),
  );
}

class _EntrySheet extends StatefulWidget {
  const _EntrySheet({required this.kind, required this.owed, required this.accent});
  final EntryKind kind;
  final double owed;
  final Color accent;
  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String _method = 'cash';

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  double get _value => parseNaira(_amount.text) ?? 0;
  String? get _problem => repaymentProblem(amount: _value, owed: widget.owed);

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final pay = widget.kind == EntryKind.payment;
    final problem = _amount.text.isEmpty ? null : _problem;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Owes ${formatNairaPrecise(widget.owed)}', style: AppType.sans(size: 14, color: t.inkMuted)),
        const SizedBox(height: AppTokens.s12),
        ManageField(
          controller: _amount,
          accent: widget.accent,
          mono: true,
          label: 'Amount',
          prefixText: '₦ ',
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [NairaInputFormatter()],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => _amount.text = formatNairaPrecise(widget.owed).replaceAll('₦', '').trim()),
            child: const Text('Full amount'),
          ),
        ),
        if (pay) ...[
          Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
            for (final m in const ['cash', 'transfer', 'card'])
              ManageChip(label: m[0].toUpperCase() + m.substring(1), on: _method == m, accent: widget.accent, onTap: () => setState(() => _method = m)),
          ]),
          const SizedBox(height: AppTokens.s12),
        ],
        ManageField(controller: _note, accent: widget.accent, hint: pay ? 'Note (optional)' : 'Why is this written off?'),
        if (problem != null) ...[
          const SizedBox(height: AppTokens.s8),
          Text(problem, style: AppType.sans(size: 12, weight: FontWeight.w600, color: t.warning)),
        ],
        const SizedBox(height: AppTokens.s16),
        TactilePressable(
          onTap: _problem != null || (!pay && _note.text.trim().isEmpty)
              ? null
              : () => Navigator.of(context).pop(EntryResult(_value, pay ? _method : 'write_off', _note.text.trim().isEmpty ? null : _note.text.trim())),
          semanticLabel: pay ? 'Save payment' : 'Write off',
          child: Opacity(
            opacity: _problem != null || (!pay && _note.text.trim().isEmpty) ? 0.6 : 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: widget.accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
              child: Text(pay ? 'Save payment' : 'Write off', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
            ),
          ),
        ),
        const SizedBox(height: AppTokens.s8),
      ]),
    );
  }
}
