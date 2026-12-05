import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/business_provider.dart';
import '../../../services/email_service.dart';
import '../../../shared_features/active_profile.dart';
import 'customer_math.dart';
import 'customer_save.dart';

/// Add a customer. Saves online or offline exactly as the old screen did (see
/// `CustomerSaver`).
class RetailAddCustomerScreen extends StatefulWidget {
  const RetailAddCustomerScreen({super.key});
  @override
  State<RetailAddCustomerScreen> createState() => _State();
}

class _State extends State<RetailAddCustomerScreen> {
  final _c = <String, TextEditingController>{};
  final _errors = <String, String>{};
  String _type = customerTypes.first;
  bool _vip = false;
  String? _photoUrl;
  bool _saving = false;
  bool _uploading = false;

  TextEditingController ctl(String k) => _c.putIfAbsent(k, () => TextEditingController());

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_uploading) return;
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 80);
      if (x == null) return;
      setState(() => _uploading = true);
      final url = await EmailService().uploadBytes(await x.readAsBytes(), x.name);
      if (!mounted) return;
      setState(() {
        _uploading = false;
        if (url != null) _photoUrl = url;
      });
      notify(context, url != null ? 'Profile photo uploaded' : 'Upload failed', tone: url != null ? IslandTone.ok : IslandTone.warn);
    } catch (_) {
      if (mounted) {
        setState(() => _uploading = false);
        notify(context, 'Upload error', tone: IslandTone.warn);
      }
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final business = context.read<BusinessProvider>().currentBusiness;
    if (business == null) {
      notify(context, 'Please select a business first', tone: IslandTone.warn);
      return;
    }
    final errs = validateCustomer(name: ctl('name').text, email: ctl('email').text, phone: ctl('phone').text);
    if (errs.isNotEmpty) {
      setState(() => _errors
        ..clear()
        ..addAll(errs));
      return;
    }
    setState(() => _saving = true);
    final result = await CustomerSaver().save(
      business.id,
      CustomerInput(
        name: ctl('name').text,
        email: ctl('email').text,
        phone: ctl('phone').text,
        address: ctl('address').text,
        city: ctl('city').text,
        state: ctl('state').text,
        notes: ctl('notes').text,
        type: _type,
        isVip: _vip,
        photoUrl: _photoUrl,
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    notify(
      context,
      result == CustomerSaveResult.synced ? 'Customer added' : 'Customer saved offline',
      subtitle: result == CustomerSaveResult.synced ? ctl('name').text.trim() : 'Will sync when online',
      badge: 'SAVED',
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        maxContentWidth: 720,
        child: SafeArea(
          child: Stack(children: [
            Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
                child: Row(children: [
                  ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                  Expanded(child: Text('Add customer', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ]),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 120),
                  children: [
                    Center(
                      child: TactilePressable(
                        onTap: _pickPhoto,
                        semanticLabel: 'Add profile photo',
                        child: CircleAvatar(
                          radius: 44,
                          backgroundColor: t.raised,
                          backgroundImage: _photoUrl != null ? NetworkImage(_photoUrl!) : null,
                          child: _uploading ? const CircularProgressIndicator() : (_photoUrl == null ? Icon(Icons.add_a_photo_outlined, color: accent) : null),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.s16),
                    Wrap(spacing: AppTokens.s8, children: [
                      for (final ty in customerTypes) ManageChip(label: ty, on: _type == ty, accent: accent, onTap: () => setState(() => _type = ty)),
                      ManageChip(label: 'VIP', on: _vip, accent: accent, icon: Icons.star_rounded, onTap: () => setState(() => _vip = !_vip)),
                    ]),
                    _section(t, 'Basic information'),
                    _field('name', 'Full name *', accent, icon: Icons.person_outline_rounded, type: TextInputType.name),
                    _field('email', 'Email', accent, icon: Icons.email_outlined, type: TextInputType.emailAddress),
                    _field('phone', 'Phone number *', accent, icon: Icons.phone_outlined, type: TextInputType.phone, hint: '+234 800 000 0000'),
                    _section(t, 'Location'),
                    _field('address', 'Address', accent),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: _field('city', 'City', accent)),
                      const SizedBox(width: AppTokens.s8),
                      Expanded(child: _field('state', 'State', accent)),
                    ]),
                    _field('notes', 'Notes', accent),
                  ],
                ),
              ),
            ]),
            Positioned(
              left: AppTokens.s16,
              right: AppTokens.s16,
              bottom: AppTokens.s12,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: TactilePressable(
                    onTap: _saving ? null : _save,
                    semanticLabel: 'Save customer',
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _saving ? t.line : accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                      child: _saving ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: t.ink)) : Text('Save customer', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _section(AppTokens t, String text) => Padding(
        padding: const EdgeInsets.only(top: AppTokens.s16, bottom: AppTokens.s8),
        child: Semantics(header: true, child: Text(text, style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink))),
      );

  Widget _field(String key, String label, Color accent, {IconData? icon, TextInputType? type, String? hint}) {
    final t = AppTokens.of(context);
    final err = _errors[key];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ManageField(
          controller: ctl(key),
          label: label,
          hint: hint,
          prefixIcon: icon,
          accent: accent,
          keyboardType: type,
          onChanged: (_) {
            if (_errors.remove(key) != null) setState(() {});
          },
        ),
        if (err != null) Padding(padding: const EdgeInsets.only(top: 4, left: 4), child: Text(err, style: AppType.sans(size: 12, color: t.danger))),
      ]),
    );
  }
}
