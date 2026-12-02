import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/utils/worker_permissions.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../services/web_download.dart' as web_download;
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../deposits/bank_deposit_math.dart';
import '../widgets/fuel_kit.dart';
import 'cash_sheets.dart';
import 'cash_tracking_math.dart';

/// Petroleum cash tracking on v2: cash at hand up top, the four totals under
/// it, then pump income, deposits, admin cash and correction history as tabs.
class FuelCashScreen extends StatelessWidget {
  const FuelCashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const Scaffold(body: FuelMessage(title: 'No business selected'));
    return TenantScope(tenantId: id, child: _Body(businessId: id));
  }
}

class _Body extends StatefulWidget {
  const _Body({required this.businessId});
  final String businessId;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  bool _loaded = false;
  Map<String, dynamic> _summary = const {};
  List<Map<String, dynamic>> _income = const [], _deposits = const [], _admin = const [], _log = const [];
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String get _role => WorkerPermissions.normalizeRole(context.read<AuthProvider>().currentUser?.role ?? '');
  bool get _isOwner => context.read<AuthProvider>().currentUser?.isOwner == true;
  bool get _allowed => canUseStationCash(role: _role, isOwner: _isOwner);
  bool get _canCorrect => canCorrectCashTotals(role: _role, isOwner: _isOwner);

  List<Map<String, dynamic>> _rows(dynamic r) => ((r['data'] as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> _load() async {
    if (!_allowed) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    final api = ManagecareApiClient.instance;
    final id = widget.businessId;
    try {
      // The five reads go out together.
      final r = await Future.wait<dynamic>([
        api.get('/api/pumps/$id/cash-summary'),
        api.get('/api/pumps/$id/cash-entries', query: {'limit': '100'}),
        api.get('/api/pumps/$id/bank-deposits', query: {'limit': '100'}),
        api.get('/api/pumps/$id/admin-cash-submissions', query: {'limit': '100'}),
        api.get('/api/pumps/$id/cash-summary/correction-log'),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = Map<String, dynamic>.from(r[0] as Map);
        _income = _rows(r[1]);
        _deposits = _rows(r[2]);
        _admin = _rows(r[3]);
        _log = _rows(r[4]);
        _loaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loaded = true);
      notify(context, 'Failed to load cash report', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _giveAdmin() async {
    final input = await showAdminCashSheet(context, accent: activeProfile(context).accent);
    if (input == null || !mounted) return;
    final u = context.read<AuthProvider>().currentUser;
    try {
      await ManagecareApiClient.instance.post('/api/pumps/${widget.businessId}/admin-cash-submissions', body: adminSubmissionBody(receiver: input.receiver, amount: input.amount, note: input.note, userId: u?.id, userName: u?.fullName ?? u?.email));
      await _load();
      if (mounted) notify(context, 'Admin cash recorded', badge: 'SAVED');
    } catch (e) {
      if (mounted) notify(context, 'Failed to record submission', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _correct() async {
    if (!_canCorrect) return;
    final input = await showCorrectionSheet(
      context,
      accent: activeProfile(context).accent,
      start: {for (final f in cashTotalFields.keys) f: depositNum(_summary[f]).toStringAsFixed(2)},
      note: '${_summary['correction_note'] ?? ''}',
    );
    if (input == null || !mounted) return;
    final u = context.read<AuthProvider>().currentUser;
    try {
      await ManagecareApiClient.instance.put('/api/pumps/${widget.businessId}/cash-summary/correction', body: correctionBody(values: input.values, note: input.note, userId: u?.id, userName: u?.fullName ?? u?.email));
      await _load();
      if (mounted) notify(context, 'Cash totals corrected', badge: 'SAVED');
    } catch (e) {
      if (mounted) notify(context, 'Failed to correct totals', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _export() async {
    try {
      final name = 'petroleum_cash_report_${DateTime.now().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '').substring(0, 12)}.csv';
      final csv = cashReportCsv(income: _income, deposits: _deposits, admin: _admin);
      if (kIsWeb) {
        web_download.downloadBytes(Uint8List.fromList(utf8.encode(csv)), name, 'text/csv');
      } else {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$name');
        await file.writeAsString(csv);
        await Share.shareXFiles([XFile(file.path)], text: 'Petroleum cash report');
      }
      if (mounted) notify(context, 'Cash report ready', badge: 'EXPORT', tone: IslandTone.info);
    } catch (e) {
      if (mounted) notify(context, 'Failed to export report', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    context.watch<AuthProvider>();
    final allowed = _allowed;
    final note = '${_summary['correction_note'] ?? ''}';

    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(title: 'Cash tracking', trailing: [
                if (allowed) ManageIconButton(tooltip: 'Download CSV', icon: Icon(Icons.download_outlined, color: t.ink), onPressed: _export),
              ]),
              Expanded(
                child: !allowed
                    ? const FuelMessage(title: 'Managers only', body: 'Only managers and admins can access cash tracking.')
                    : !_loaded
                        ? const FuelListSkeleton()
                        : RefreshIndicator(
                            onRefresh: _load,
                            color: profile.accent,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                              children: [
                                HeroKpiCard(
                                  accent: profile.accent,
                                  label: 'Cash at hand',
                                  amount: depositNum(_summary['balance_cash_at_hand']),
                                  format: formatNairaPrecise,
                                  deltaLabel: 'ON HAND',
                                  subline: 'After deposits and admin cash',
                                  spark: const [],
                                  footerLeft: 'Pump cash ${formatNaira(depositNum(_summary['cash_income']))}',
                                  footerRight: 'POS ${formatNaira(depositNum(_summary['pos_income']))}',
                                ),
                                const SizedBox(height: AppTokens.s8),
                                Row(children: [
                                  Expanded(child: FuelStat(label: 'Bank deposits', value: formatNairaPrecise(depositNum(_summary['total_bank_deposits'])))),
                                  const SizedBox(width: AppTokens.s8),
                                  Expanded(child: FuelStat(label: 'Admin cash', value: formatNairaPrecise(depositNum(_summary['total_admin_submissions'])))),
                                ]),
                                if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text('Admin correction: $note', style: AppType.sans(size: 12, color: t.inkMuted))),
                                const SizedBox(height: AppTokens.s12),
                                SizedBox(
                                  height: 48,
                                  child: ListView(scrollDirection: Axis.horizontal, children: [
                                    ManageChip(label: 'Cash to admin', on: false, accent: profile.accent, icon: Icons.admin_panel_settings_outlined, onTap: _giveAdmin),
                                    if (_canCorrect) ManageChip(label: 'Correct totals', on: false, accent: profile.accent, icon: Icons.edit_note_outlined, onTap: _correct),
                                  ]),
                                ),
                                SizedBox(
                                  height: 48,
                                  child: ListView(scrollDirection: Axis.horizontal, children: [
                                    for (final (i, l) in ['Pump income', 'Deposits', 'Admin cash', if (_log.isNotEmpty) 'Edit history'].indexed) ManageChip(label: l, on: _tab == i, accent: profile.accent, onTap: () => setState(() => _tab = i)),
                                  ]),
                                ),
                                const SizedBox(height: AppTokens.s8),
                                ..._section(t),
                              ],
                            ),
                          ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  List<Widget> _section(AppTokens t) {
    final tab = _tab == 3 && _log.isEmpty ? 0 : _tab;
    final (rows, empty) = switch (tab) {
      0 => (_income, 'No approved pump cash income yet.'),
      1 => (_deposits, 'No bank deposits yet.'),
      2 => (_admin, 'No cash given to admin yet.'),
      _ => (_log, 'No edits yet.'),
    };
    if (rows.isEmpty) return [Padding(padding: const EdgeInsets.only(top: AppTokens.s24), child: FuelMessage(title: empty))];
    Widget row(IconData icon, String title, String sub, String right) => Padding(
          padding: const EdgeInsets.only(bottom: AppTokens.s8),
          child: ManageCard(
            padding: const EdgeInsets.all(AppTokens.s12),
            child: Row(children: [
              Icon(icon, color: t.inkMuted, size: 22),
              const SizedBox(width: AppTokens.s12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 15, weight: FontWeight.w800, color: t.ink)),
                  Text(sub, maxLines: 3, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: t.inkMuted)),
                ]),
              ),
              if (right.isNotEmpty) Text(right, style: AppType.mono(size: 12, color: t.inkMuted)),
            ]),
          ),
        );
    return [
      for (final e in rows)
        switch (tab) {
          0 => row(Icons.local_gas_station_outlined, formatNairaPrecise(depositNum(e['total_amount'])), 'Pump ${e['pump_number'] ?? ''} · ${e['worker_name'] ?? 'N/A'}\nCash ${formatNairaPrecise(depositNum(e['cash_amount']))} · POS ${formatNairaPrecise(depositNum(e['pos_amount']))}', ''),
          1 => row(Icons.account_balance_outlined, formatNairaPrecise(depositNum(e['amount'])), '${e['bank_name'] ?? ''} · ${e['depositor_name'] ?? ''}', 'Bal ${formatNaira(depositNum(e['balance_cash_at_hand']))}'),
          2 => row(Icons.admin_panel_settings_outlined, formatNairaPrecise(depositNum(e['amount'])), '${e['receiver_name'] ?? ''} · ${e['submitted_by_name'] ?? 'N/A'}', 'Bal ${formatNaira(depositNum(e['balance_cash_at_hand']))}'),
          _ => row(
              Icons.history,
              '${e['corrected_by_name'] ?? 'Admin'}',
              '${e['corrected_at'] ?? ''}\nCash ${formatNairaPrecise(depositNum(e['cash_income_before']))} → ${formatNairaPrecise(depositNum(e['cash_income_after']))}\nBank ${formatNairaPrecise(depositNum(e['total_bank_deposits_before']))} → ${formatNairaPrecise(depositNum(e['total_bank_deposits_after']))}\n${e['note'] ?? ''}',
              ''),
        },
    ];
  }
}
