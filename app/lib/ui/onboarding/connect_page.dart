import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/onboarding_state.dart';
import '../providers/provider_form_page.dart';
import '../theme/app_icons.dart';
import 'onboarding_scaffold.dart';

/// First-run model step: add a custom provider, or set it up later. Models are
/// only ever configured as custom providers; there is no API key entry.
class ConnectPage extends ConsumerWidget {
  const ConnectPage({super.key, required this.onDone});

  /// Called after adding a provider, or choosing "稍后设置".
  final VoidCallback onDone;

  /// The add-provider form over this step; it does not need the local engine.
  Future<void> _addProvider(BuildContext context, WidgetRef ref) async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ProviderFormPage()));
    if (id == null || !context.mounted) return;
    await ref.read(onboardingPrefsProvider.notifier).setKeySkipped(true);
    onDone();
  }

  Future<void> _setUpLater(WidgetRef ref) async {
    await ref.read(onboardingPrefsProvider.notifier).setKeySkipped(true);
    onDone();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return OnboardingScaffold(
      children: [
        const Spacer(),
        OnboardingHeader(icon: AppIcons.providers, title: l10n.shellCustomProviderTitle, message: l10n.shellCustomProviderHint),
        const Spacer(flex: 2),
        const SizedBox(height: 24),
        FilledButton(onPressed: () => _addProvider(context, ref), child: Text(l10n.viewModelAddProvider)),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => _setUpLater(ref),
          style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
          child: Text(l10n.shellSetUpLater),
        ),
      ],
    );
  }
}
