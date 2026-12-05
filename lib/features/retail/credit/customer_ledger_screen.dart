import 'package:flutter/material.dart';
import '../../../shared_features/active_profile.dart';
import 'package:provider/provider.dart';

import '../../../business_profiles/business_profiles.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/naira_input_formatter.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import '../history/sale_permissions.dart';
import 'credit_entry_sheet.dart';
import 'credit_math.dart';
import 'credit_repository.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _day(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// One customer's credit: what they owe, how late it is, every entry, and the
/// manager actions (repayment, write-off, limit). Pops with true when
/// anything changed so the list can refresh.
class CustomerLedgerScreen extends StatefulWidget {
  const CustomerLedgerScreen({super.key, required this.repo, required this.customerId, required this.name});
  final CreditRepository repo;
  final String customerId;
  final String name;

  @override
  State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}

class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  DebtorRow? _customer;
  CreditAccount? _account;
  Object? _error;
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.repo.ledger(widget.customerId);
      if (!mounted) return;
      setState(() {
        _customer = r.customer;
        _account = CreditAccount.fromEntries(r.ledger);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// ManageChip needs a tap handler, so a disabled chip gets one that does nothing.
  VoidCallback _off(bool disabled, VoidCallback f) => disabled ? () {} : f;

  bool get _allowed => canManageCredit(context.read<AuthProvider>());

  Future<void> _run(Future<void> Function() job, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      _changed = true;
      if (mounted) notify(context, done, subtitle: widget.name, badge: 'CREDIT', tone: IslandTone.ok);
      await _load();
    } catch (e) {
      if (mounted) notify(context, 'Could not save', subtitle: 'Nothing was changed. Try again.', badge: 'CREDIT', tone: IslandTone.warn);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _entry(EntryKind kind, Color accent) async {
    final acc = _account;
    if (acc == null || !_allowed) return;
    final r = await showCreditEntrySheet(context, kind: kind, owed: acc.balance, accent: accent);
    if (r == null || !mounted) return;
    final by = context.read<AuthProvider>().currentUser?.fullName;
    if (kind == EntryKind.writeOff) {
      final ok = await showManageDialog<bool>(
        context,
        title: 'Write off ${formatNairaPrecise(r.amount)}?',
        message: 'This clears the debt without money coming in. It cannot be undone.',
        accent: accent,
        actions: const [DialogAction('Cancel', false), DialogAction('Write off', true, primary: true, destructive: true)],
      );
      if (ok != true) return;
      await _run(() => widget.repo.writeOff(widget.customerId, r.amount, note: r.note, byName: by), 'Debt written off');
    } else {
      await _run(() => widget.repo.pay(widget.customerId, r.amount, method: r.method, note: r.note, byName: by), 'Payment recorded');
    }
  }

  Future<void> _limit(Color accent) async {
    final c = _customer;
    if (c == null || !_allowed) return;
    final ctl = TextEditingController(text: c.limit > 0 ? c.limit.toStringAsFixed(c.limit % 1 == 0 ? 0 : 2) : '');
    final ok = await showManageDialog<bool>(
      context,
      title: 'Credit limit',
      message: 'The most ${widget.name} may owe at once. Zero means no credit.',
      accent: accent,
      body: ManageField(
        controller: ctl,
        accent: accent,
        mono: true,
        label: 'Limit',
        prefixText: '₦ ',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: const [NairaInputFormatter()],
      ),
      actions: const [DialogAction('Cancel', false), DialogAction('Save', true, primary: true)],
    );
    final value = parseNaira(ctl.text) ?? 0;
    Future.delayed(const Duration(milliseconds: 500), ctl.dispose);
    if (ok != true || !mounted) return;
    await _run(() => widget.repo.setLimit(widget.customerId, value), 'Limit saved');
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final acc = _account;
    final now = DateTime.now();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        body: AmbientBackground(
          maxContentWidth: 720,
          accent: accent,
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
                child: Row(children: [
                  ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                  Expanded(child: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ]),
              ),
              Expanded(
                child: _loading && acc == null
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null && acc == null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(AppTokens.s24),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Text('Could not load this account', style: AppType.sans(size: 16, weight: FontWeight.w800, color: t.ink)),
                                const SizedBox(height: AppTokens.s12),
                                ManageChip(label: 'Try again', on: true, accent: accent, onTap: _load),
                              ]),
                            ),
                          )
                        : _body(t, accent, acc!, now),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _body(AppTokens t, Color accent, CreditAccount acc, DateTime now) {
    final c = _customer!;
    final ageing = acc.ageing(now);
    final history = acc.entries.reversed.toList();
    return RefreshIndicator(
      onRefresh: _load,
      color: accent,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s24),
        children: [
          ManageCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Owes', style: AppType.sans(size: 13, color: t.inkMuted)),
              OdometerText(value: acc.balance, format: formatNairaPrecise, style: AppType.mono(size: 32, weight: FontWeight.w700, color: t.ink)),
              const SizedBox(height: AppTokens.s8),
              Row(children: [
                Expanded(child: Text('Limit ${formatNairaPrecise(c.limit)}', style: AppType.sans(size: 13, color: t.inkMuted))),
                if (acc.overdue(now) > 0) StatusChip(label: '${formatNaira(acc.overdue(now))} overdue', tone: StatusTone.warning),
              ]),
            ]),
          ),
          const SizedBox(height: AppTokens.s12),
          if (_allowed)
            Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
              ManageChip(label: 'Record payment', icon: Icons.payments_rounded, on: true, accent: accent, onTap: _off(_busy || acc.balance <= 0, () => _entry(EntryKind.payment, accent))),
              ManageChip(label: 'Set limit', icon: Icons.tune_rounded, on: false, accent: accent, onTap: _off(_busy, () => _limit(accent))),
              ManageChip(label: 'Write off', icon: Icons.remove_circle_outline_rounded, on: false, accent: accent, onTap: _off(_busy || acc.balance <= 0, () => _entry(EntryKind.writeOff, accent))),
            ])
          else
            Text('Managers and owners only', style: AppType.sans(size: 13, color: t.inkMuted)),
          if (acc.open.isNotEmpty) ...[
            const SizedBox(height: AppTokens.s16),
            ManageCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text('How late', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
                const SizedBox(height: AppTokens.s8),
                for (final b in AgeBucket.values)
                  if ((ageing[b] ?? 0) > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(child: Text(b.label, style: AppType.sans(size: 14, color: t.ink))),
                        Text(formatNairaPrecise(ageing[b]!), style: AppType.mono(size: 14, color: b == AgeBucket.current ? t.inkMuted : t.warning)),
                      ]),
                    ),
              ]),
            ),
            const SizedBox(height: AppTokens.s12),
            ManageCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text('Unpaid sales', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
                const SizedBox(height: AppTokens.s8),
                for (final o in acc.open)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(
                        child: Text(
                          'Sold ${_day(o.entry.at)} · ${daysOverdue(o.dueOn, now) > 0 ? '${daysOverdue(o.dueOn, now)} days late' : 'due ${_day(o.dueOn)}'}',
                          style: AppType.sans(size: 13, color: t.inkMuted),
                        ),
                      ),
                      Text(formatNairaPrecise(o.remaining), style: AppType.mono(size: 14, color: t.ink)),
                    ]),
                  ),
              ]),
            ),
          ],
          const SizedBox(height: AppTokens.s12),
          ManageCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text('History', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.ink))),
              const SizedBox(height: AppTokens.s8),
              if (history.isEmpty) Text('Nothing yet.', style: AppType.sans(size: 14, color: t.inkMuted)),
              for (final e in history)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          switch (e.type) {
                            LedgerType.charge => 'Sold on credit',
                            LedgerType.payment => 'Payment${e.method == null ? '' : ' (${e.method})'}',
                            LedgerType.writeOff => 'Written off',
                          },
                          style: AppType.sans(size: 14, weight: FontWeight.w600, color: t.ink),
                        ),
                        Text([_day(e.at), if (e.by != null && e.by!.isNotEmpty) e.by!, if (e.note != null) e.note!].join(' · '),
                            style: AppType.sans(size: 12, color: t.inkMuted)),
                      ]),
                    ),
                    Text('${e.type == LedgerType.charge ? '+' : '−'}${formatNairaPrecise(e.amount)}',
                        style: AppType.mono(size: 14, color: e.type == LedgerType.charge ? t.warning : t.success)),
                  ]),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}
