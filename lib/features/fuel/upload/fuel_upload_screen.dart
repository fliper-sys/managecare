import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/amount_formatter.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/industry_specific/gas/utils/pump_config_cache.dart';
import '../../../presentation/industry_specific/gas/utils/pump_row_mapper.dart';
import '../../../presentation/industry_specific/gas/utils/pump_upload_offline_queue.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../services/managecare_api_client.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../widgets/fuel_kit.dart';
import 'fuel_offline_uploads_screen.dart';
import 'upload_math.dart';
import 'upload_photos.dart';
import 'upload_submit.dart';

/// Pump daily upload on v2. Same fields, safeguards and submit rules as the
/// old `PumpDailyUploadScreen`; see `upload_submit.dart` for the pipeline.
class FuelUploadScreen extends StatelessWidget {
  const FuelUploadScreen({super.key, this.prefillUpload});
  final Map<String, dynamic>? prefillUpload;

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: FuelMessage(title: 'No business selected'));
    return TenantScope(tenantId: id, child: _Body(businessId: id, prefill: prefillUpload));
  }
}

class _Body extends StatefulWidget {
  const _Body({required this.businessId, this.prefill});
  final String businessId;
  final Map<String, dynamic>? prefill;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  static const _poll = Duration(seconds: 15);

  final _opening = TextEditingController();
  final _closing = TextEditingController();
  final _analogOpening = TextEditingController();
  final _analogClosing = TextEditingController();
  final _shiftOpen = TextEditingController();
  final _shiftClose = TextEditingController();
  final _pos = TextEditingController();
  final Map<int, TextEditingController> _notes = {for (final d in uploadDenominations) d: TextEditingController()};
  final Map<UploadPhoto, PhotoRef> _photos = {};

  List<Map<String, dynamic>> _pumps = const [];
  bool _pumpsLoaded = false;
  String? _pumpId;
  String? _loadedFor;
  double? _prevClosing, _prevAnalog, _prevShiftCash;
  bool _saving = false;
  int _waiting = 0;
  UploadPhoto? _capturing;
  Timer? _timer;
  Timer? _draftTimer;

  Map<String, dynamic>? get _pump {
    for (final p in _pumps) {
      if (p['id']?.toString() == _pumpId) return p;
    }
    return null;
  }

  List<TextEditingController> get _all => [_opening, _closing, _analogOpening, _analogClosing, _shiftOpen, _shiftClose, _pos, ..._notes.values];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _applyPrefill();
      final cached = await PumpConfigCache.load(widget.businessId);
      if (mounted && !_pumpsLoaded && cached.isNotEmpty) _setPumps(cached);
      _loadPumps();
      _timer = Timer.periodic(_poll, (_) => _loadPumps());
      await _syncQueue();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _draftTimer?.cancel();
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  void _applyPrefill() {
    final u = widget.prefill;
    if (u == null || u.isEmpty) return;
    _pumpId = u['pumpId']?.toString();
    _opening.text = prefillNumber(u['openingVolume']);
    _closing.text = prefillNumber(u['closingVolume']);
    _analogOpening.text = prefillNumber(u['analogOpeningVolume']);
    _analogClosing.text = prefillNumber(u['analogClosingVolume']);
    _shiftOpen.text = prefillNumber(u['shiftOpeningCash']);
    _shiftClose.text = prefillNumber(u['shiftCloseCash']);
    _pos.text = prefillNumber(u['posAmount']);
    _photos[UploadPhoto.opening] = PhotoRef(url: u['openingPhotoUrl']?.toString(), path: u['openingPhotoPath']?.toString());
    _photos[UploadPhoto.closing] = PhotoRef(url: u['closingPhotoUrl']?.toString(), path: u['closingPhotoPath']?.toString());
    _photos[UploadPhoto.shiftOpeningCash] = PhotoRef(url: u['shiftOpeningCashPhotoUrl']?.toString(), path: u['shiftOpeningCashPhotoPath']?.toString());
    _photos[UploadPhoto.shiftCloseCash] = PhotoRef(url: u['shiftCloseCashPhotoUrl']?.toString(), path: u['shiftCloseCashPhotoPath']?.toString());
    _restoreNotes(u['cashBreakdown']);
    if (mounted) setState(() {});
  }

  void _restoreNotes(Object? raw) {
    if (raw == null) return;
    final by = restoreBreakdown(raw);
    for (final d in uploadDenominations) {
      final p = by[d] ?? 0;
      _notes[d]!.text = p <= 0 ? '' : '$p';
    }
  }

  Future<void> _syncQueue() async {
    try {
      final n = await PumpUploadOfflineQueue.sync(widget.businessId);
      if (n > 0 && mounted) notify(context, n == 1 ? '1 offline upload synced' : '$n offline uploads synced', badge: 'SYNCED');
    } catch (_) {}
    await _countWaiting();
  }

  Future<void> _countWaiting() async {
    final n = await PumpUploadOfflineQueue.pendingCount(widget.businessId);
    if (mounted && n != _waiting) setState(() => _waiting = n);
  }

  Future<void> _loadPumps() async {
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/pumps', query: {'isActive': 'true'});
      final rows = ((r['data'] as List?) ?? []).cast<Map<String, dynamic>>().map(pumpRowToJson).toList();
      if (!mounted) return;
      final sorted = PumpConfigCache.sort(rows);
      if (sorted.isNotEmpty && !PumpConfigCache.same(sorted, _pumps)) {
        await PumpConfigCache.save(widget.businessId, sorted);
        if (!mounted) return;
      }
      _setPumps(sorted.isNotEmpty ? sorted : _pumps, loaded: true);
    } catch (_) {
      if (mounted && !_pumpsLoaded) setState(() => _pumpsLoaded = true);
    }
  }

  void _setPumps(List<Map<String, dynamic>> pumps, {bool loaded = false}) {
    setState(() {
      _pumps = pumps;
      _pumpsLoaded = _pumpsLoaded || loaded || pumps.isNotEmpty;
    });
    final first = pumps.isEmpty ? null : pumps.first['id']?.toString();
    if (_pumpId == null && first != null) _pick(first);
    if (_pumpId != null && _loadedFor != _pumpId) _enter(_pumpId!, keepFields: widget.prefill != null && _loadedFor == null);
  }

  void _pick(String id) {
    if (_pumpId == id && _loadedFor == id) return;
    setState(() => _pumpId = id);
    _enter(id, keepFields: false);
  }

  /// Loads the saved draft (unless a re-submit is pre-filling) and what the last shift left.
  Future<void> _enter(String id, {required bool keepFields}) async {
    _loadedFor = id;
    if (!keepFields) {
      for (final c in _all) {
        c.clear();
      }
      _photos.clear();
      _prevClosing = _prevAnalog = _prevShiftCash = null;
      final d = await PumpUploadDraftCache.load(widget.businessId, id);
      if (!mounted || _pumpId != id) return;
      _opening.text = d['openingVolume']?.toString() ?? '';
      _closing.text = d['closingVolume']?.toString() ?? '';
      _analogOpening.text = d['analogOpeningVolume']?.toString() ?? '';
      _analogClosing.text = d['analogClosingVolume']?.toString() ?? '';
      _shiftOpen.text = d['shiftOpeningCash']?.toString() ?? '';
      _shiftClose.text = d['shiftCloseCash']?.toString() ?? '';
      _pos.text = d['posAmount']?.toString() ?? '';
      PhotoRef ref(String k) => PhotoRef(url: d['${k}PhotoUrl']?.toString(), path: d['${k}PhotoPath']?.toString());
      _photos[UploadPhoto.opening] = ref('opening');
      _photos[UploadPhoto.closing] = ref('closing');
      _photos[UploadPhoto.shiftOpeningCash] = ref('shiftOpeningCash');
      _photos[UploadPhoto.shiftCloseCash] = ref('shiftCloseCash');
      _restoreNotes(d['cashBreakdown'] ?? d['cash_breakdown']);
      setState(() {});
    }
    try {
      final r = await ManagecareApiClient.instance.get('/api/pumps/${widget.businessId}/uploads/latest', query: {'pumpId': id});
      final latest = r == null ? null : pumpUploadRowToJson(Map<String, dynamic>.from(r as Map));
      var analog = await PumpAnalogClosingCache.load(widget.businessId, id);
      final remoteAnalog = uploadNum(latest?['analogClosingVolume']);
      if (remoteAnalog != null) analog = remoteAnalog;
      if (analog != null) await PumpAnalogClosingCache.save(widget.businessId, id, analog);
      if (!mounted || _pumpId != id) return;
      setState(() {
        _prevClosing = uploadNum(latest?['closingVolume']);
        _prevShiftCash = uploadNum(latest?['shiftCloseCash']);
        _prevAnalog = analog;
        if (_prevClosing != null && _opening.text.trim().isEmpty) _opening.text = _prevClosing!.toStringAsFixed(3);
        if (_prevShiftCash != null && _shiftOpen.text.trim().isEmpty) _shiftOpen.text = _prevShiftCash!.toStringAsFixed(2);
        if (analog != null && _analogOpening.text.trim().isEmpty) _analogOpening.text = analog.toStringAsFixed(3);
      });
    } catch (_) {
      // Offline: the fields keep what the draft held.
    }
  }

  void _changed() {
    setState(() {});
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), _saveDraft);
  }

  Future<void> _saveDraft() async {
    final id = _pumpId;
    if (id == null) return;
    String u(UploadPhoto p) => _photos[p]?.url ?? '';
    await PumpUploadDraftCache.save(widget.businessId, id, {
      'openingVolume': _opening.text.trim(),
      'closingVolume': _closing.text.trim(),
      'analogOpeningVolume': _analogOpening.text.trim(),
      'analogClosingVolume': _analogClosing.text.trim(),
      'shiftOpeningCash': _shiftOpen.text.trim(),
      'shiftCloseCash': _shiftClose.text.trim(),
      'todayPumpCash': cashEntriesTotal(_entries).toString(),
      'cashBreakdown': [for (final e in _entries) e.toJson()],
      'posAmount': _pos.text.trim(),
      'shiftOpeningCashPhotoUrl': _photos[UploadPhoto.shiftOpeningCash]?.url,
      'shiftOpeningCashPhotoPath': _photos[UploadPhoto.shiftOpeningCash]?.path,
      'shiftCloseCashPhotoUrl': _photos[UploadPhoto.shiftCloseCash]?.url,
      'shiftCloseCashPhotoPath': _photos[UploadPhoto.shiftCloseCash]?.path,
      'openingPhotoUrl': _photos[UploadPhoto.opening]?.url,
      'openingPhotoPath': _photos[UploadPhoto.opening]?.path,
      'closingPhotoUrl': _photos[UploadPhoto.closing]?.url,
      'closingPhotoPath': _photos[UploadPhoto.closing]?.path,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  List<CashEntry> get _entries => cashEntries({for (final d in uploadDenominations) d: _notes[d]!.text});

  Future<void> _capture(UploadPhoto kind) async {
    if (_capturing != null) return;
    setState(() => _capturing = kind);
    final r = await capturePumpPhoto(
      businessId: widget.businessId,
      onLocalFile: (p) {
        if (mounted) setState(() => _photos[kind] = (_photos[kind] ?? const PhotoRef()).copyWith(path: p));
      },
    );
    if (!mounted) return;
    setState(() {
      _capturing = null;
      if (!r.cancelled) _photos[kind] = PhotoRef(path: r.path ?? _photos[kind]?.path, url: r.url);
    });
    if (r.error != null) notify(context, 'Photo saved on this device', subtitle: r.error ?? '', tone: IslandTone.warn);
    if (!r.cancelled) _saveDraft();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final pump = _pump;
    if (pump == null) return;
    // Set before any await: a fast double tap must not submit twice.
    setState(() => _saving = true);
    final opening = uploadText(_opening.text);
    final closing = uploadText(_closing.text);
    final blocker = uploadBlocker(photosOk: allPhotosTaken(_photos), opening: opening, closing: closing);
    if (blocker != null) {
      notify(context, blocker, tone: IslandTone.warn);
      setState(() => _saving = false);
      return;
    }
    final retail = context.read<RetailProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final result = await UploadSubmitter(
      onPhotoFailed: (l) {
        if (mounted) notify(context, 'Unable to upload $l image', tone: IslandTone.warn);
      },
    ).submit(UploadInput(
      businessId: widget.businessId,
      pump: pump,
      opening: opening,
      closing: closing,
      analogOpening: uploadText(_analogOpening.text),
      analogClosing: uploadText(_analogClosing.text),
      shiftOpeningCash: uploadText(_shiftOpen.text),
      shiftCloseCash: uploadText(_shiftClose.text),
      hasShiftCashEntry: _shiftOpen.text.trim().isNotEmpty || _shiftClose.text.trim().isNotEmpty,
      hasAnalogEntry: _analogClosing.text.trim().isNotEmpty && _prevAnalog != null,
      breakdown: _entries,
      pos: uploadText(_pos.text),
      photos: Map.of(_photos),
      previousClosing: _prevClosing,
      previousAnalogClosing: _prevAnalog,
      previousShiftClosingCash: _prevShiftCash,
      userId: user?.id,
      userName: user?.fullName ?? user?.email,
      badgeId: retail.selectedPetroleumBadgeId,
      badgeNumber: retail.selectedPetroleumBadgeNumber,
      resubmittedFromId: widget.prefill?['id']?.toString(),
      queuedId: widget.prefill?['queuedId']?.toString(),
    ));
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result.outcome) {
      case UploadOutcome.submitted:
        notify(context, 'Sent for manager review', badge: 'SENT');
        Navigator.of(context).pop();
      case UploadOutcome.queued:
        notify(context, 'Saved offline', subtitle: 'It enters manager review once synced.', tone: IslandTone.info);
        Navigator.of(context).pop();
      case UploadOutcome.duplicate:
        notify(context, 'Already submitted', subtitle: 'This exact pump upload has already been sent.', tone: IslandTone.warn);
      case UploadOutcome.noPrice:
        notify(context, 'Unable to resolve the current product price', tone: IslandTone.warn);
      case UploadOutcome.failed:
        notify(context, 'Failed to save pump upload', subtitle: result.error ?? '', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final pump = _pump;
    final price = (pump?['productPrice'] as num?)?.toDouble() ?? 0.0;
    final opening = uploadText(_opening.text);
    final closing = uploadText(_closing.text);
    final volume = meterVolume(opening, closing);
    final entries = _entries;
    final cash = cashEntriesTotal(entries);
    final pos = uploadText(_pos.text);
    final taken = photosTaken(_photos);
    final blocker = uploadBlocker(photosOk: allPhotosTaken(_photos), opening: opening, closing: closing);
    final diff = openingCashDiff(current: uploadText(_shiftOpen.text), previousClose: _prevShiftCash);

    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        child: SafeArea(
          child: FuelPage(
            child: Column(children: [
              FuelHeader(
                title: 'Pump volume upload',
                subtitle: 'Sent to a manager for review',
                trailing: [
                  Badge(
                    isLabelVisible: _waiting > 0,
                    label: Text('$_waiting'),
                    child: ManageIconButton(
                      tooltip: 'Offline uploads',
                      icon: Icon(Icons.cloud_off_outlined, color: t.ink),
                      onPressed: () async {
                        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FuelOfflineUploadsScreen()));
                        _countWaiting();
                      },
                    ),
                  ),
                ],
              ),
              Expanded(
                child: !_pumpsLoaded
                    ? const FuelListSkeleton()
                    : _pumps.isEmpty
                        ? const FuelMessage(title: 'No pumps set up', body: 'Ask a manager to add pumps in Pump configuration.')
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
                            children: [
                              SizedBox(
                                height: 40,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _pumps.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: AppTokens.s8),
                                  itemBuilder: (_, i) {
                                    final p = _pumps[i];
                                    return ManageChip(
                                      label: 'Pump ${p['pumpNumber'] ?? i + 1} · ${p['productName'] ?? ''}',
                                      on: p['id']?.toString() == _pumpId,
                                      accent: accent,
                                      onTap: () => _pick(p['id'].toString()),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: AppTokens.s16),
                              _section(t, 'Meter readings', [
                                _field(_opening, 'Opening volume', decimals: 3, suffix: 'L'),
                                _field(_closing, 'Closing volume', decimals: 3, suffix: 'L'),
                                _field(_analogOpening, 'Analog opening', decimals: 3),
                                _field(_analogClosing, 'Analog closing today', decimals: 3),
                              ]),
                              if (volume > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: AppTokens.s8),
                                  child: Row(children: [
                                    Expanded(child: FuelStat(label: 'Dispensed', value: '${volume.toStringAsFixed(3)} L')),
                                    const SizedBox(width: AppTokens.s8),
                                    Expanded(child: FuelStat(label: 'Expected', value: price > 0 ? formatNairaPrecise(expectedAmount(volume, price)) : '—')),
                                  ]),
                                ),
                              const SizedBox(height: AppTokens.s16),
                              _section(t, 'Shift cash', [
                                _field(_shiftOpen, 'Shift opening cash', prefix: '₦'),
                                _field(_shiftClose, 'Shift close cash', prefix: '₦'),
                              ]),
                              if (diff != null && diff.abs() >= 0.01)
                                Padding(
                                  padding: const EdgeInsets.only(top: AppTokens.s8),
                                  child: StatusChip(label: 'Opening cash is ${formatNairaPrecise(diff.abs())} ${diff < 0 ? 'below' : 'above'} last close', tone: StatusTone.warning),
                                ),
                              const SizedBox(height: AppTokens.s16),
                              _section(t, 'Cash counted', [
                                Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
                                  for (final d in uploadDenominations)
                                    SizedBox(
                                      width: 104,
                                      child: ManageField(
                                        controller: _notes[d],
                                        label: '₦$d',
                                        hint: '0',
                                        mono: true,
                                        accent: accent,
                                        keyboardType: TextInputType.number,
                                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                        onChanged: (_) => _changed(),
                                      ),
                                    ),
                                ]),
                                Padding(
                                  padding: const EdgeInsets.only(top: AppTokens.s8),
                                  child: Row(children: [
                                    Text('Cash total', style: AppType.sans(size: 13, color: t.inkMuted)),
                                    const Spacer(),
                                    Text(formatNairaPrecise(cash), style: AppType.mono(size: 16, weight: FontWeight.w800, color: t.ink)),
                                  ]),
                                ),
                                _field(_pos, 'POS amount', prefix: '₦'),
                              ]),
                              const SizedBox(height: AppTokens.s16),
                              Row(children: [
                                Expanded(child: Semantics(header: true, child: Text('Photos', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink)))),
                                StatusChip(label: '$taken of 4', tone: taken == 4 ? StatusTone.success : StatusTone.neutral),
                              ]),
                              const SizedBox(height: AppTokens.s8),
                              LayoutBuilder(builder: (context, c) {
                                final w = (c.maxWidth - AppTokens.s8) / 2;
                                return Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
                                  for (final p in UploadPhoto.values) SizedBox(width: w, child: _photoTile(t, accent, p)),
                                ]);
                              }),
                              const SizedBox(height: AppTokens.s16),
                              ManageCard(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                  _line(t, 'Cash', formatNairaPrecise(cash)),
                                  _line(t, 'POS', formatNairaPrecise(pos)),
                                  _line(t, 'Total paid', formatNairaPrecise(cash + pos), bold: true),
                                ]),
                              ),
                              const SizedBox(height: AppTokens.s12),
                              if (blocker != null && (closing > 0 || taken > 0))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: AppTokens.s8),
                                  child: Text(blocker, style: AppType.sans(size: 12, color: t.warning)),
                                ),
                              TactilePressable(
                                onTap: _saving ? null : _submit,
                                semanticLabel: 'Submit pump upload',
                                child: Container(
                                  height: 52,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: _saving ? t.line : accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                                  child: _saving
                                      ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: t.ink))
                                      : Text('Submit for review', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                                ),
                              ),
                            ],
                          ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _section(AppTokens t, String title, List<Widget> kids) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: Text(title, style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink))),
        const SizedBox(height: AppTokens.s8),
        for (var i = 0; i < kids.length; i++) ...[if (i > 0) const SizedBox(height: AppTokens.s8), kids[i]],
      ]);

  Widget _field(TextEditingController c, String label, {int decimals = 2, String? prefix, String? suffix}) => ManageField(
        controller: c,
        label: label,
        prefixText: prefix,
        suffixText: suffix,
        mono: true,
        accent: activeProfile(context).accent,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [AmountInputFormatter(decimalDigits: decimals)],
        onChanged: (_) => _changed(),
      );

  Widget _line(AppTokens t, String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Text(k, style: AppType.sans(size: 13, color: t.inkMuted)),
          const Spacer(),
          Text(v, style: AppType.mono(size: bold ? 16 : 14, weight: bold ? FontWeight.w800 : FontWeight.w600, color: t.ink)),
        ]),
      );

  Widget _photoTile(AppTokens t, Color accent, UploadPhoto kind) {
    final ref = _photos[kind];
    final has = ref?.has == true;
    final busy = _capturing == kind;
    Widget preview;
    if (ref?.path != null && ref!.path!.isNotEmpty && !kIsWeb) {
      preview = Image.file(File(ref.path!), fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, __, ___) => _placeholder(t, Icons.image_not_supported_outlined));
    } else if (ref?.url != null && ref!.url!.isNotEmpty) {
      preview = Image.network(ref.url!, fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, __, ___) => _placeholder(t, Icons.check_circle_outline_rounded));
    } else {
      preview = _placeholder(t, Icons.photo_camera_outlined);
    }
    return TactilePressable(
      onTap: busy ? null : () => _capture(kind),
      semanticLabel: '${uploadPhotoLabel(kind)} photo, ${has ? 'taken, tap to retake' : 'not taken, tap to take'}',
      child: Container(
        height: 132,
        decoration: BoxDecoration(
          color: t.raised,
          borderRadius: BorderRadius.circular(AppTokens.rRow),
          border: Border.all(color: has ? t.success : t.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          preview,
          Align(
            alignment: Alignment.bottomLeft,
            child: Container(
              width: double.infinity,
              color: t.surface,
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s8, vertical: AppTokens.s4),
              child: Text(busy ? 'Uploading…' : uploadPhotoLabel(kind), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 11, weight: FontWeight.w700, color: t.ink)),
            ),
          ),
          if (busy) const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
      ),
    );
  }

  Widget _placeholder(AppTokens t, IconData icon) => Container(color: t.raised, alignment: Alignment.center, child: Icon(icon, color: t.inkMuted, size: 28));
}
