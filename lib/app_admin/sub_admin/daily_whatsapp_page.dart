import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/repositories/admin_repository.dart';
import '../../services/report_service.dart';
import '../../services/whatsapp_service.dart';
import '../admin_theme.dart';
import 'daily_whatsapp_math.dart';

/// The one section a sub admin can use: pick a day, then for any business open
/// the daily sales summary in WhatsApp or send the daily report to its owner.
class SubAdminDailyWhatsAppPage extends StatefulWidget {
  const SubAdminDailyWhatsAppPage({super.key});
  @override
  State<SubAdminDailyWhatsAppPage> createState() => _State();
}

class _State extends State<SubAdminDailyWhatsAppPage> {
  final _repo = AdminRepository();
  final _search = TextEditingController();
  late Future<List<Map<String, dynamic>>> _future;
  DateTime _date = DateTime.now();
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _future = _repo.fetchSubAdminBusinesses();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2023), lastDate: DateTime.now());
    if (d != null) setState(() => _date = d);
  }

  Future<void> _run(String key, Future<void> Function() job) async {
    if (_busy.contains(key)) return;
    setState(() => _busy.add(key));
    try {
      await job();
    } catch (e) {
      _toast('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  Future<void> _openWhatsApp(Map<String, dynamic> b) => _run('wa-${b['id']}', () async {
        final phone = (b['phone'] ?? '').toString();
        if (waPhone(phone).isEmpty) return _toast('Owner phone number not available');
        final data = await _repo.getDailySalesSummary('${b['id']}', _date);
        final msg = dailyMessage(businessName: '${b['name'] ?? ''}', date: _date, data: data);
        final ok = await launchUrl(waLink(phone, msg), mode: LaunchMode.externalApplication);
        if (!ok) _toast('Could not open WhatsApp');
      });

  Future<void> _sendReport(Map<String, dynamic> b) => _run('rp-${b['id']}', () async {
        final phone = (b['phone'] ?? '').toString();
        final id = '${b['id']}';
        final webhook = dailyWebhook(b);
        _toast('Sending daily report to owner...');
        final ok = await WhatsAppService().sendRecentTransactions(businessId: id, to: phone, limit: 30, webhookUrl: webhook);
        var fallback = false;
        try {
          fallback = await ReportService().triggerForBusiness(
            businessId: id,
            webhookUrl: webhook,
            payload: {'businessId': id, 'businessName': b['name'] ?? '', 'date': DateTime.now().toIso8601String(), 'transactions': []},
          );
        } catch (_) {}
        _toast((ok || fallback) ? 'Daily report sent.' : 'Failed to send daily report');
      });

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: 'Search businesses', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.event_rounded, size: 18), label: Text(dateLabel(_date))),
        ]),
      ),
      Expanded(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            if (snap.hasError) {
              return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Could not load businesses'),
                TextButton(onPressed: () => setState(() => _future = _repo.fetchSubAdminBusinesses()), child: const Text('Retry')),
              ]));
            }
            final list = filterBusinesses(snap.data ?? [], _search.text);
            if (list.isEmpty) return Center(child: Text('No businesses found', style: TextStyle(color: context.adminTextSecondary)));
            return RefreshIndicator(
              onRefresh: () async {
                setState(() => _future = _repo.fetchSubAdminBusinesses());
                await _future;
              },
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                itemCount: list.length,
                itemBuilder: (context, i) => Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _card(context, list[i])),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }

  Widget _card(BuildContext context, Map<String, dynamic> b) {
    final id = '${b['id']}';
    final waBusy = _busy.contains('wa-$id');
    final rpBusy = _busy.contains('rp-$id');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: context.adminCardDecoration(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${b['name'] ?? 'Business'}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: context.adminTextPrimary)),
        const SizedBox(height: 2),
        Text('${b['business_type'] ?? ''}${(b['phone'] ?? '').toString().isEmpty ? '' : ' · ${b['phone']}'}', style: TextStyle(fontSize: 12, color: context.adminTextSecondary)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: waBusy ? null : () => _openWhatsApp(b),
            icon: waBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chat_rounded, size: 18),
            label: const Text('WhatsApp summary'),
          ),
          OutlinedButton.icon(
            onPressed: rpBusy ? null : () => _sendReport(b),
            icon: rpBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded, size: 18),
            label: const Text('Send daily report'),
          ),
        ]),
      ]),
    );
  }
}
