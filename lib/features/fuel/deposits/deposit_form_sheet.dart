import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/naira_input_formatter.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/email_service.dart';
import '../../../services/managecare_api_client.dart';
import '../history/fuel_history_data.dart';
import 'bank_deposit_math.dart';

/// Records one bank deposit. Closes with true once it is saved.
Future<bool?> showDepositSheet(BuildContext context, {required String businessId, required Color accent}) =>
    showManageSheet<bool>(context, title: 'Record deposit', builder: (_) => _Form(businessId: businessId, accent: accent));

class _Form extends StatefulWidget {
  const _Form({required this.businessId, required this.accent});
  final String businessId;
  final Color accent;
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final _depositor = TextEditingController(), _amount = TextEditingController(), _bank = TextEditingController(), _number = TextEditingController(), _name = TextEditingController();
  DateTime _date = DateTime.now();
  TimeOfDay _time = TimeOfDay.now();
  String? _receipt;
  bool _saving = false, _uploading = false;

  @override
  void dispose() {
    for (final c in [_depositor, _amount, _bank, _number, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickReceipt() async {
    if (_uploading) return;
    setState(() => _uploading = true);
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (picked == null) return;
      final url = await EmailService().uploadBytes(await picked.readAsBytes(), picked.name);
      if (mounted) setState(() => _receipt = url);
    } catch (e) {
      if (mounted) notify(context, 'Receipt upload failed', subtitle: '$e', tone: IslandTone.warn);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    final amount = parseNaira(_amount.text) ?? 0;
    final blocker = depositBlocker(depositor: _depositor.text, bank: _bank.text, amount: amount);
    if (blocker != null) {
      notify(context, blocker, tone: IslandTone.warn);
      return;
    }
    setState(() => _saving = true);
    final user = context.read<AuthProvider>().currentUser;
    try {
      await ManagecareApiClient.instance.post(
        '/api/pumps/${widget.businessId}/bank-deposits',
        body: depositBody(
          depositor: _depositor.text,
          date: _date,
          hour: _time.hour,
          minute: _time.minute,
          amount: amount,
          bank: _bank.text,
          accountNumber: _number.text,
          accountName: _name.text,
          receiptUrl: _receipt,
          recordedBy: user?.id,
          recordedByName: user?.fullName ?? user?.email,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        notify(context, 'Failed to save deposit', subtitle: '$e', tone: IslandTone.warn);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final a = widget.accent;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ManageField(controller: _depositor, label: 'Depositor name', accent: a, autofocus: true),
        const SizedBox(height: AppTokens.s12),
        ManageField(controller: _amount, label: 'Deposited cash', prefixText: '₦', mono: true, accent: a, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: const [NairaInputFormatter()]),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          Expanded(
            child: ManageChip(
              label: fuelDay(_date),
              on: false,
              accent: a,
              icon: Icons.event_outlined,
              onTap: () async {
                final p = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)));
                if (p != null) setState(() => _date = p);
              },
            ),
          ),
          Expanded(
            child: ManageChip(
              label: _time.format(context),
              on: false,
              accent: a,
              icon: Icons.schedule_outlined,
              onTap: () async {
                final p = await showTimePicker(context: context, initialTime: _time);
                if (p != null) setState(() => _time = p);
              },
            ),
          ),
        ]),
        const SizedBox(height: AppTokens.s12),
        ManageField(controller: _bank, label: 'Bank deposited', accent: a),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          Expanded(child: ManageField(controller: _number, label: 'Account number', mono: true, accent: a, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly])),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: ManageField(controller: _name, label: 'Account name', accent: a)),
        ]),
        const SizedBox(height: AppTokens.s12),
        ManageChip(
          label: _uploading ? 'Uploading…' : (_receipt == null ? 'Upload receipt' : 'Receipt uploaded'),
          on: _receipt != null,
          accent: a,
          icon: _receipt == null ? Icons.upload_file_outlined : Icons.check_circle_outline,
          onTap: _pickReceipt,
        ),
        const SizedBox(height: AppTokens.s16),
        TactilePressable(
          onTap: _saving ? null : _save,
          semanticLabel: 'Record deposit',
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: a, borderRadius: BorderRadius.circular(AppTokens.rControl)),
            child: _saving ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: t.onAccent)) : Text('Record deposit', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
          ),
        ),
      ]),
    );
  }
}
