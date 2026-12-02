import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../history/fuel_history_data.dart';
import '../widgets/fuel_kit.dart';
import 'upload_review_math.dart';

/// What the manager decided.
class ReviewDecision {
  const ReviewDecision({required this.action, required this.values, required this.lines, required this.note, required this.reason});

  /// `approve`, `declined` or `faulty`.
  final String action;
  final Map<String, double> values;
  final List<CashLine> lines;
  final String note;
  final String reason;
}

/// One pump upload, laid out for review: photos, readings, cash, log, then the
/// decision bar. Pops with a [ReviewDecision], or null when cancelled.
class FuelReviewDetailScreen extends StatefulWidget {
  const FuelReviewDetailScreen({super.key, required this.businessId, required this.upload});
  final String businessId;
  final Map<String, dynamic> upload;
  @override
  State<FuelReviewDetailScreen> createState() => _FuelReviewDetailScreenState();
}

class _FuelReviewDetailScreenState extends State<FuelReviewDetailScreen> {
  late final Map<String, TextEditingController> _fields;
  late final List<CashLine> _original;
  late final List<TextEditingController> _pieces;
  final _note = TextEditingController();
  final _reason = TextEditingController();
  List<Map<String, dynamic>> _log = const [];
  bool _logLoaded = false;

  Map<String, dynamic> get _u => widget.upload;

  @override
  void initState() {
    super.initState();
    final start = reviewStartValues(_u);
    _fields = {for (final e in start.entries) e.key: TextEditingController(text: e.value.toString())};
    _original = cashLinesFrom(_u['cashBreakdown']);
    _pieces = [for (final l in _original) TextEditingController(text: '${l.pieces}')];
    _loadLog();
  }

  @override
  void dispose() {
    for (final c in [..._fields.values, ..._pieces, _note, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadLog() async {
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/upload-adjustments', query: {'uploadId': '${_u['id']}', 'limit': '50'});
      final rows = ((r['data'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      if (mounted) setState(() {
        _log = rows;
        _logLoaded = true;
      });
    } catch (_) {
      // The review stays usable without the audit log.
      if (mounted) setState(() => _logLoaded = true);
    }
  }

  List<CashLine> get _lines => [for (var i = 0; i < _original.length; i++) CashLine(denomination: _original[i].denomination, pieces: int.tryParse(_pieces[i].text) ?? 0)];

  void _decide(String action) {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(ReviewDecision(
      action: action,
      values: {for (final e in _fields.entries) e.key: double.tryParse(e.value.text.trim()) ?? 0},
      lines: _lines,
      note: _note.text.trim(),
      reason: _reason.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final profile = activeProfile(context);
    final photos = <(String, String)>[
      ('Shift opening cash', '${_u['shiftOpeningCashPhotoUrl'] ?? ''}'),
      ('Shift close cash', '${_u['shiftCloseCashPhotoUrl'] ?? ''}'),
      ('Opening pump volume', '${_u['openingPhotoUrl'] ?? ''}'),
      ('Closing pump volume', '${_u['closingPhotoUrl'] ?? ''}'),
    ].where((p) => p.$2.isNotEmpty).toList();
    final lines = _lines;

    return Scaffold(
      body: AmbientBackground(
        accent: profile.accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(title: 'Pump ${_u['pumpNumber'] ?? ''} review', subtitle: '${_u['productName'] ?? 'Fuel'} · ${_u['workerName'] ?? 'N/A'}'),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s16),
                  children: [
                    if (photos.isNotEmpty) ...[
                      _Head('Photos'),
                      const SizedBox(height: AppTokens.s8),
                      SizedBox(
                        height: 160,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: photos.length,
                          separatorBuilder: (_, __) => const SizedBox(width: AppTokens.s8),
                          itemBuilder: (_, i) => _Photo(label: photos[i].$1, url: photos[i].$2),
                        ),
                      ),
                      const SizedBox(height: AppTokens.s16),
                    ],
                    _Head('Readings'),
                    const SizedBox(height: AppTokens.s8),
                    LayoutBuilder(builder: (context, c) {
                      final cols = c.maxWidth >= 520 ? 2 : 1;
                      final w = (c.maxWidth - AppTokens.s8 * (cols - 1)) / cols;
                      return Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
                        for (final e in reviewFields.entries)
                          SizedBox(
                            width: w,
                            child: ManageField(
                              controller: _fields[e.key],
                              label: e.key == 'sold_volume' ? '${e.value} (calculated)' : e.value,
                              mono: true,
                              enabled: e.key != 'sold_volume',
                              accent: profile.accent,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))],
                            ),
                          ),
                      ]);
                    }),
                    const SizedBox(height: AppTokens.s16),
                    _Head('Cash by denomination'),
                    const SizedBox(height: AppTokens.s8),
                    if (_original.isEmpty)
                      Text('No cash denomination breakdown recorded.', style: AppType.sans(size: 13, color: t.inkMuted))
                    else
                      ManageCard(
                        padding: const EdgeInsets.all(AppTokens.s12),
                        child: Column(children: [
                          for (var i = 0; i < _original.length; i++)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(children: [
                                SizedBox(width: 84, child: Text(formatNaira(_original[i].denomination), style: AppType.mono(size: 14, weight: FontWeight.w700, color: t.ink))),
                                Text('×', style: AppType.sans(size: 14, color: t.inkMuted)),
                                const SizedBox(width: AppTokens.s8),
                                SizedBox(
                                  width: 88,
                                  child: ManageField(controller: _pieces[i], hint: 'Pieces', mono: true, accent: profile.accent, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], onChanged: (_) => setState(() {})),
                                ),
                                const Spacer(),
                                Text(formatNaira(lines[i].amount), style: AppType.mono(size: 14, color: t.ink)),
                              ]),
                            ),
                          Divider(color: t.line),
                          Row(children: [
                            Text('Total', style: AppType.sans(size: 13, weight: FontWeight.w700, color: t.inkMuted)),
                            const Spacer(),
                            Text(formatNaira(cashLinesTotal(lines)), style: AppType.mono(size: 15, weight: FontWeight.w800, color: t.ink)),
                          ]),
                        ]),
                      ),
                    const SizedBox(height: AppTokens.s16),
                    _Head('Review log'),
                    const SizedBox(height: AppTokens.s8),
                    if (!_logLoaded)
                      const SkeletonBlock(height: 48, radius: AppTokens.rRow)
                    else if (_log.isEmpty)
                      Text('No previous review changes recorded.', style: AppType.sans(size: 13, color: t.inkMuted))
                    else
                      for (final a in _log)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppTokens.s8),
                          child: ManageCard(
                            padding: const EdgeInsets.all(AppTokens.s12),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${a['action'] ?? 'change'} by ${a['adjusted_by_name'] ?? 'N/A'}', style: AppType.sans(size: 13, weight: FontWeight.w700, color: t.ink)),
                              const SizedBox(height: 2),
                              Text(
                                (a['changes'] as List?)?.whereType<Map>().isNotEmpty == true ? (a['changes'] as List).whereType<Map>().map(adjustmentLine).join('\n') : '${a['note'] ?? ''}',
                                style: AppType.mono(size: 12, color: t.inkMuted),
                              ),
                            ]),
                          ),
                        ),
                    const SizedBox(height: AppTokens.s16),
                    ManageField(controller: _note, label: 'Manager note', accent: profile.accent),
                    const SizedBox(height: AppTokens.s8),
                    ManageField(controller: _reason, label: 'Decline or fault reason', accent: profile.accent),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16),
                child: Row(children: [
                  Expanded(child: _Action(label: 'Faulty', accent: profile.accent, filled: false, onTap: () => _decide('faulty'))),
                  const SizedBox(width: AppTokens.s8),
                  Expanded(child: _Action(label: 'Decline', accent: profile.accent, filled: false, onTap: () => _decide('declined'))),
                  const SizedBox(width: AppTokens.s8),
                  Expanded(flex: 2, child: _Action(label: 'Approve', accent: profile.accent, filled: true, onTap: () => _decide('approve'))),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(header: true, child: Text(text, style: AppType.sans(size: 13, weight: FontWeight.w800, color: AppTokens.of(context).ink)));
}

class _Action extends StatelessWidget {
  const _Action({required this.label, required this.accent, required this.filled, required this.onTap});
  final String label;
  final Color accent;
  final bool filled;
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
        decoration: BoxDecoration(
          color: filled ? accent : t.surface,
          borderRadius: BorderRadius.circular(AppTokens.rControl),
          border: filled ? null : Border.all(color: t.line),
        ),
        child: Text(label, style: AppType.sans(size: 15, weight: FontWeight.w800, color: filled ? t.onAccent : t.ink)),
      ),
    );
  }
}

/// A tappable photo that opens full size.
class _Photo extends StatelessWidget {
  const _Photo({required this.label, required this.url});
  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    Widget image(BoxFit fit) => Image.network(
          url,
          fit: fit,
          cacheWidth: 800,
          loadingBuilder: (_, child, p) => p == null ? child : const SkeletonBlock(height: 160, radius: AppTokens.rRow),
          errorBuilder: (_, __, ___) => Center(child: Text('Image unavailable', style: AppType.sans(size: 12, color: t.inkMuted))),
        );
    return TactilePressable(
      semanticLabel: '$label. Tap to enlarge.',
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: t.surface,
          insetPadding: const EdgeInsets.all(AppTokens.s16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.all(AppTokens.s12), child: Text(label, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink))),
            Flexible(child: InteractiveViewer(child: image(BoxFit.contain))),
          ]),
        ),
      ),
      child: SizedBox(
        width: 220,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTokens.rRow),
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: t.raised, child: image(BoxFit.cover)),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ColoredBox(color: t.surface.withOpacity(0.85), child: Padding(padding: const EdgeInsets.all(AppTokens.s8), child: Text(label, style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.ink)))),
            ),
          ]),
        ),
      ),
    );
  }
}
