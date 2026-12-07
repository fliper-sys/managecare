import 'package:flutter/material.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import 'auth_shell.dart';

/// The v2 sign-in screen body. The old screen keeps all the sign-in logic and
/// routing; this only draws it and reports taps.
class LoginV2View extends StatelessWidget {
  const LoginV2View({
    super.key,
    required this.isWorker,
    required this.onModeChanged,
    required this.emailController,
    required this.workerController,
    required this.passwordController,
    required this.passwordVisible,
    required this.onToggleVisible,
    required this.emailError,
    required this.passwordError,
    required this.onEdited,
    required this.busy,
    required this.onSubmit,
    required this.onForgot,
    required this.onRegister,
    required this.onMarketer,
    required this.onMarkTap,
  });

  final bool isWorker;
  final ValueChanged<bool> onModeChanged;
  final TextEditingController emailController;
  final TextEditingController workerController;
  final TextEditingController passwordController;
  final bool passwordVisible;
  final VoidCallback onToggleVisible;
  final String? emailError;
  final String? passwordError;
  final VoidCallback onEdited;
  final bool busy;
  final VoidCallback onSubmit;
  final VoidCallback onForgot;
  final VoidCallback onRegister;
  final VoidCallback onMarketer;
  final VoidCallback onMarkTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return AuthShell(
      eyebrow: isWorker ? 'Shift-ready access for staff' : 'Operations hub for business owners',
      title: isWorker ? 'Step into your shift with clarity.' : 'Run the day without losing the details.',
      body: isWorker
          ? 'Clock into sales, payments and customer flow with a faster staff sign-in.'
          : 'Track sales, stock, staff, payments and reports from one focused workspace built for busy businesses.',
      points: const [
        AuthPoint(Icons.point_of_sale_rounded, 'Sales', 'Keep checkout and records moving'),
        AuthPoint(Icons.notifications_active_rounded, 'Alerts', 'Timely operational reminders'),
        AuthPoint(Icons.insights_rounded, 'Reports', 'See what matters next'),
      ],
      onMarkTap: onMarkTap,
      form: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(isWorker ? 'Worker sign in' : 'Owner sign in', style: AppType.sans(size: 22, weight: FontWeight.w800, color: t.ink)),
          const SizedBox(height: AppTokens.s4),
          Text(isWorker ? 'Use the email and password your owner gave you.' : 'Welcome back. Sign in to your business.', style: AppType.sans(size: 13, color: t.inkMuted)),
          const SizedBox(height: AppTokens.s16),
          Row(children: [
            Expanded(child: ManageChip(label: 'Owner', icon: Icons.storefront_outlined, on: !isWorker, accent: t.brand, onTap: () => onModeChanged(false))),
            const SizedBox(width: AppTokens.s8),
            Expanded(child: ManageChip(label: 'Worker', icon: Icons.badge_outlined, on: isWorker, accent: t.brand, onTap: () => onModeChanged(true))),
          ]),
          const SizedBox(height: AppTokens.s24),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: isWorker
                ? ManageField(
                    key: const ValueKey('worker'),
                    controller: workerController,
                    label: 'Worker email',
                    hint: 'name@business.com',
                    prefixIcon: Icons.badge_outlined,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    errorText: emailError,
                    onChanged: (_) => onEdited(),
                  )
                : ManageField(
                    key: const ValueKey('owner'),
                    controller: emailController,
                    label: 'Email address',
                    hint: 'name@business.com',
                    prefixIcon: Icons.email_outlined,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    errorText: emailError,
                    onChanged: (_) => onEdited(),
                  ),
          ),
          const SizedBox(height: AppTokens.s16),
          ManageField(
            controller: passwordController,
            label: 'Password',
            hint: 'Enter your password',
            prefixIcon: Icons.lock_outline,
            obscureText: !passwordVisible,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            errorText: passwordError,
            suffix: VisibilityToggle(visible: passwordVisible, onTap: onToggleVisible),
            onChanged: (_) => onEdited(),
            onSubmitted: (_) => onSubmit(),
          ),
          if (!isWorker)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onForgot, child: Text('Forgot password?', style: AppType.sans(size: 13, weight: FontWeight.w700, color: t.brand))),
            )
          else
            const SizedBox(height: AppTokens.s8),
          const SizedBox(height: AppTokens.s8),
          AuthButton(label: isWorker ? 'Start shift' : 'Enter dashboard', icon: Icons.arrow_forward_rounded, busy: busy, onTap: onSubmit),
          const SizedBox(height: AppTokens.s16),
          if (!isWorker)
            Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text("Don't have an account? ", style: AppType.sans(size: 13, color: t.inkMuted)),
              TextButton(onPressed: onRegister, child: Text('Create one', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.brand))),
            ]),
          Center(
            child: TextButton.icon(
              onPressed: onMarketer,
              icon: Icon(Icons.campaign_outlined, size: 18, color: t.inkMuted),
              label: Text('Marketers login', style: AppType.sans(size: 13, color: t.inkMuted)),
            ),
          ),
        ]),
      ),
    );
  }
}
