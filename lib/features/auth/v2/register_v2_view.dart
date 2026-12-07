import 'package:flutter/material.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../auth_math.dart';
import 'auth_shell.dart';

/// The v2 create-account screen body. The old screen keeps the registration
/// call and routing; this draws the form and reports taps.
class RegisterV2View extends StatelessWidget {
  const RegisterV2View({
    super.key,
    required this.name,
    required this.email,
    required this.phone,
    required this.referral,
    required this.password,
    required this.confirm,
    required this.passwordVisible,
    required this.confirmVisible,
    required this.onTogglePassword,
    required this.onToggleConfirm,
    required this.errors,
    required this.onEdited,
    required this.accepted,
    required this.onAccepted,
    required this.busy,
    required this.onSubmit,
    required this.onSignIn,
  });

  final TextEditingController name;
  final TextEditingController email;
  final TextEditingController phone;
  final TextEditingController referral;
  final TextEditingController password;
  final TextEditingController confirm;
  final bool passwordVisible;
  final bool confirmVisible;
  final VoidCallback onTogglePassword;
  final VoidCallback onToggleConfirm;

  /// Field key ('name', 'email', 'phone', 'referral', 'password', 'confirm',
  /// 'terms') to its message; missing means no error.
  final Map<String, String> errors;
  final VoidCallback onEdited;
  final bool accepted;
  final ValueChanged<bool> onAccepted;
  final bool busy;
  final VoidCallback onSubmit;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final strength = passwordStrength(password.text);
    final strengthColor = [t.danger, t.warning, t.info, t.success][strength];
    final matches = confirm.text.isNotEmpty && confirm.text == password.text;
    return AuthShell(
      eyebrow: 'Create your workspace',
      title: 'Start running your business in minutes.',
      body: 'Create an account, pick your business type and get a workspace shaped for the way you work.',
      onBack: onSignIn,
      points: const [
        AuthPoint(Icons.category_outlined, 'Built for your trade', 'Retail, bakery, fuel, hotel and more'),
        AuthPoint(Icons.groups_outlined, 'Bring your team', 'Give workers the access they need'),
        AuthPoint(Icons.cloud_done_outlined, 'Works offline', 'Keep selling when the network drops'),
      ],
      form: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Create account', style: AppType.sans(size: 22, weight: FontWeight.w800, color: t.ink)),
          const SizedBox(height: AppTokens.s4),
          Text('It takes about a minute.', style: AppType.sans(size: 13, color: t.inkMuted)),
          const SizedBox(height: AppTokens.s24),
          ManageField(controller: name, label: 'Full name', hint: 'Enter your full name', prefixIcon: Icons.person_outline, textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next, autofillHints: const [AutofillHints.name], errorText: errors['name'], onChanged: (_) => onEdited()),
          const SizedBox(height: AppTokens.s12),
          ManageField(controller: email, label: 'Email address', hint: 'name@business.com', prefixIcon: Icons.email_outlined, keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next, autofillHints: const [AutofillHints.email], errorText: errors['email'], onChanged: (_) => onEdited()),
          const SizedBox(height: AppTokens.s12),
          ManageField(controller: phone, label: 'Phone number', hint: 'Enter your phone number', prefixIcon: Icons.phone_outlined, keyboardType: TextInputType.phone, textInputAction: TextInputAction.next, autofillHints: const [AutofillHints.telephoneNumber], errorText: errors['phone'], onChanged: (_) => onEdited()),
          const SizedBox(height: AppTokens.s12),
          ManageField(controller: referral, label: 'Referral email (optional)', hint: 'Who referred you?', prefixIcon: Icons.link_rounded, keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next, errorText: errors['referral'], onChanged: (_) => onEdited()),
          const SizedBox(height: AppTokens.s12),
          ManageField(
            controller: password,
            label: 'Password',
            hint: 'Create a strong password',
            prefixIcon: Icons.lock_outline,
            obscureText: !passwordVisible,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            errorText: errors['password'],
            suffix: VisibilityToggle(visible: passwordVisible, onTap: onTogglePassword),
            onChanged: (_) => onEdited(),
          ),
          if (password.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppTokens.s8),
              child: Row(children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: (strength + 1) / 4),
                      duration: const Duration(milliseconds: 240),
                      builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 6, color: strengthColor, backgroundColor: t.line),
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.s12),
                Text(strengthLabels[strength], style: AppType.sans(size: 12, weight: FontWeight.w700, color: strengthColor)),
              ]),
            ),
          const SizedBox(height: AppTokens.s12),
          ManageField(
            controller: confirm,
            label: 'Confirm password',
            hint: 'Re-enter your password',
            prefixIcon: Icons.lock_outline,
            obscureText: !confirmVisible,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.newPassword],
            errorText: errors['confirm'],
            suffix: VisibilityToggle(visible: confirmVisible, onTap: onToggleConfirm),
            onChanged: (_) => onEdited(),
            onSubmitted: (_) => onSubmit(),
          ),
          if (confirm.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppTokens.s8),
              child: Row(children: [
                Icon(matches ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 16, color: matches ? t.success : t.warning),
                const SizedBox(width: AppTokens.s8),
                Text(matches ? 'Passwords match' : 'Passwords do not match yet', style: AppType.sans(size: 12, weight: FontWeight.w600, color: matches ? t.success : t.warning)),
              ]),
            ),
          const SizedBox(height: AppTokens.s16),
          TactilePressable(
            onTap: () => onAccepted(!accepted),
            semanticLabel: 'Accept the terms and conditions',
            child: Container(
              padding: const EdgeInsets.all(AppTokens.s12),
              decoration: BoxDecoration(
                color: t.raised,
                borderRadius: BorderRadius.circular(AppTokens.rControl),
                border: Border.all(color: errors['terms'] != null ? t.danger : t.line),
              ),
              child: Row(children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: accepted ? t.brand : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: accepted ? t.brand : t.inkFaint, width: 1.5),
                  ),
                  child: accepted ? Icon(Icons.check_rounded, size: 16, color: t.onBrand) : null,
                ),
                const SizedBox(width: AppTokens.s12),
                Expanded(
                  child: Text.rich(TextSpan(text: 'I agree to the ', style: AppType.sans(size: 13, color: t.inkMuted, height: 1.4), children: [
                    TextSpan(text: 'Terms & Conditions', style: AppType.sans(size: 13, weight: FontWeight.w700, color: t.brand)),
                  ])),
                ),
              ]),
            ),
          ),
          if (errors['terms'] != null)
            Padding(
              padding: const EdgeInsets.only(left: AppTokens.s4, top: AppTokens.s4),
              child: Text(errors['terms']!, style: AppType.sans(size: 12, weight: FontWeight.w600, color: t.danger)),
            ),
          const SizedBox(height: AppTokens.s24),
          AuthButton(label: 'Create account', icon: Icons.arrow_forward_rounded, busy: busy, onTap: onSubmit),
          const SizedBox(height: AppTokens.s12),
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Already have an account? ', style: AppType.sans(size: 13, color: t.inkMuted)),
            TextButton(onPressed: onSignIn, child: Text('Sign in', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.brand))),
          ]),
        ]),
      ),
    );
  }
}
