import 'package:flutter/material.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/naira_input_formatter.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import 'cash_tracking_math.dart';

const _num = TextInputType.numberWithOptions(decimal: true);

class _Save extends StatelessWidget {
  const _Save({required this.label, required this.accent, required this.onTap});
  final String label;
  final Color accent;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
        child: Text(label, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
      ),
    );
  }
}

EdgeInsets _pad(BuildContext c) => EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16 + MediaQuery.viewInsetsOf(c).bottom);

class AdminSubmissionInput {
  const AdminSubmissionInput({required this.receiver, required this.amount, required this.note});
  final String receiver, note;
  final double amount;
}

Future<AdminSubmissionInput?> showAdminCashSheet(BuildContext context, {required Color accent}) =>
    showManageSheet<AdminSubmissionInput>(context, title: 'Cash given to admin', builder: (_) => _Admin(accent: accent));

class _Admin extends StatefulWidget {
  const _Admin({required this.accent});
  final Color accent;
  @override
  State<_Admin> createState() => _AdminState();
}

class _AdminState extends State<_Admin> {
  final _who = TextEditingController(), _amount = TextEditingController(), _note = TextEditingController();

  @override
  void dispose() {
    _who.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final amount = parseNaira(_amount.text) ?? 0;
    final blocker = adminSubmissionBlocker(receiver: _who.text, amount: amount);
    if (blocker != null) {
      notify(context, blocker, tone: IslandTone.warn);
      return;
    }
    Navigator.pop(context, AdminSubmissionInput(receiver: _who.text, amount: amount, note: _note.text));
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: _pad(context),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ManageField(controller: _who, label: 'Admin receiver name', accent: widget.accent, autofocus: true),
          const SizedBox(height: AppTokens.s12),
          ManageField(controller: _amount, label: 'Amount', prefixText: '₦', mono: true, accent: widget.accent, keyboardType: _num, inputFormatters: const [NairaInputFormatter()]),
          const SizedBox(height: AppTokens.s12),
          ManageField(controller: _note, label: 'Note', accent: widget.accent, onSubmitted: (_) => _save()),
          const SizedBox(height: AppTokens.s16),
          _Save(label: 'Save', accent: widget.accent, onTap: _save),
        ]),
      );
}

class CorrectionInput {
  const CorrectionInput({required this.values, required this.note});
  final Map<String, String> values;
  final String note;
}

Future<CorrectionInput?> showCorrectionSheet(BuildContext context, {required Color accent, required Map<String, String> start, required String note}) =>
    showManageSheet<CorrectionInput>(context, title: 'Correct cash totals', builder: (_) => _Correct(accent: accent, start: start, note: note));

class _Correct extends StatefulWidget {
  const _Correct({required this.accent, required this.start, required this.note});
  final Color accent;
  final Map<String, String> start;
  final String note;
  @override
  State<_Correct> createState() => _CorrectState();
}

class _CorrectState extends State<_Correct> {
  late final _c = {for (final k in cashTotalFields.keys) k: TextEditingController(text: widget.start[k])};
  late final _note = TextEditingController(text: widget.note);

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return SingleChildScrollView(
      padding: _pad(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Edits are logged with your name and the note below.', style: AppType.sans(size: 12, color: t.inkMuted)),
        const SizedBox(height: AppTokens.s12),
        for (final e in cashTotalFields.entries) ...[
          ManageField(controller: _c[e.key], label: e.value, prefixText: '₦', mono: true, accent: widget.accent, keyboardType: _num, inputFormatters: const [NairaInputFormatter()]),
          const SizedBox(height: AppTokens.s8),
        ],
        ManageField(controller: _note, label: 'Correction note', accent: widget.accent),
        const SizedBox(height: AppTokens.s16),
        _Save(label: 'Save correction', accent: widget.accent, onTap: () => Navigator.pop(context, CorrectionInput(values: {for (final e in _c.entries) e.key: e.value.text}, note: _note.text))),
      ]),
    );
  }
}
