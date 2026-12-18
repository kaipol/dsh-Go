import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/onboarding_state.dart';
import '../providers/provider_form_page.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'api_key_page.dart';
import 'onboarding_scaffold.dart';

/// First-run "connect DeepSeek" step: enter an API key, choose another provider,
/// or skip for now. DeepSeek account sign-in is intentionally not offered here.
class ConnectPage extends ConsumerStatefulWidget {
  const ConnectPage({super.key, required this.onDone});

  /// Called after saving a key or custom provider, or choosing "稍后设置".
  final VoidCallback onDone;

  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  bool _keyEntry = false;
  int _depth = 0;
  bool _forward = true;

  /// The add-provider form over this step; it does not need the local engine.
  Future<void> _otherProvider() async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ProviderFormPage()));
    if (id == null || !mounted) return;
    await ref.read(onboardingPrefsProvider.notifier).setKeySkipped(true);
    widget.onDone();
  }

  Future<void> _skip() async {
    await ref.read(onboardingPrefsProvider.notifier).setKeySkipped(true);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final Widget page;
    if (_keyEntry) {
      page = ApiKeyPage(
        key: const ValueKey('key'),
        onDone: widget.onDone,
        onBack: () => setState(() => _keyEntry = false),
      );
    } else {
      page = _Choose(
        key: const ValueKey('choose'),
        onApiKey: () => setState(() => _keyEntry = true),
        onOther: _otherProvider,
        onSkip: _skip,
      );
    }
    final depth = page is _Choose ? 0 : 1;
    if (depth != _depth) {
      _forward = depth > _depth;
      _depth = depth;
    }
    return PopScope<void>(
      canPop: page is _Choose,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_keyEntry) setState(() => _keyEntry = false);
      },
      child: OnboardingSwitcher(forward: _forward, child: page),
    );
  }
}

class _Choose extends StatelessWidget {
  const _Choose({super.key, required this.onApiKey, required this.onOther, required this.onSkip});

  final VoidCallback onApiKey;
  final VoidCallback onOther;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return OnboardingScaffold(
      children: [
        const Spacer(),
        OnboardingHeader(
          icon: AppIcons.apiKey,
          title: l10n.shellEnterApiKey,
          message: l10n.shellApiKeyBilling,
        ),
        const Spacer(flex: 2),
        const SizedBox(height: 24),
        FilledButton(onPressed: onApiKey, child: Text(l10n.shellUseApiKey)),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (label, onTap) in [(l10n.shellOtherProviders, onOther), (l10n.shellSetUpLater, onSkip)])
              Expanded(
                child: TextButton(
                  onPressed: onTap,
                  style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
                  child: Text(label),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
