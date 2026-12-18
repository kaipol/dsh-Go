export 'provider_widgets.dart' show LoginCapsule;

// 自定义模型渠道。

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/read_list_identity.dart';
import '../../state/providers_state.dart';
import '../../state/read_list_cache.dart';
import '../common/list_page_row.dart';
import '../common/read_list_status.dart';
import '../features/feature_kit.dart';
import '../features/feature_widgets.dart';
import '../settings/index/spots.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'new_chat_defaults_card.dart';
import 'provider_detail_page.dart';
import 'provider_form_page.dart';
import 'provider_widgets.dart';

class ProvidersPage extends ConsumerWidget {
  const ProvidersPage({super.key});

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final conn = ref.watch(readListLiveConnectionProvider);
    final async = ref.watch(customProvidersProvider);
    final view = ref.watch(providerListViewProvider);
    final snapshot = view.authoritative ? async.value : null;
    final status = view.readOnly && (view.value != null || snapshot != null) ? readListStatusText(view.status) : null;
    return AppPage.list(
      title: l10n.engineProvidersTitle,
      subtitle: status == null ? null : Text(status, maxLines: 1, overflow: TextOverflow.ellipsis),
      children: [
        const NewChatDefaultsCard(),
        if (view.value?.supported == false)
          FeatureMessage(
            icon: AppIcons.unsupported,
            title: l10n.engineProvidersUnsupported,
            body: l10n.engineProvidersUnavailableBody,
          )
        else if (view.value != null)
          _CustomCard(cached: view.value, readOnly: true, onOpen: (_) {}, onAdd: () {})
        else if (conn == null)
          FeatureMessage(
            icon: AppIcons.offline,
            title: l10n.engineProvidersNotConnected,
            body: l10n.engineProvidersStartEngine,
          )
        else if (snapshot == null && async.hasError)
          FeatureMessage(
            icon: AppIcons.error,
            title: l10n.engineProviderReadFailed,
            body: describeProviderError(async.error!),
            action: (l10n.commonRetry, () => ref.invalidate(customProvidersProvider)),
          )
        else if (snapshot == null)
          const QuietSpinner(padding: EdgeInsets.symmetric(vertical: 40))
        else if (!snapshot.supported)
          FeatureMessage(
            icon: AppIcons.unsupported,
            title: l10n.engineProvidersUnsupported,
            body: l10n.engineProvidersUnavailableBody,
            action: (l10n.commonRetry, () => ref.invalidate(customProvidersProvider)),
          )
        else
          _CustomCard(
            snapshot: snapshot,
            readOnly: view.readOnly,
            onOpen: (id) {
              if (!ref.read(providerListViewProvider).readOnly &&
                  identical(ref.read(customProvidersProvider).value, snapshot)) {
                _push(context, ProviderDetailPage(providerId: id));
              }
            },
            onAdd: () {
              if (!ref.read(providerListViewProvider).readOnly &&
                  identical(ref.read(customProvidersProvider).value, snapshot)) {
                _push(context, const ProviderFormPage());
              }
            },
          ),
      ],
    );
  }
}

class _CustomCard extends StatelessWidget {
  const _CustomCard({this.snapshot, this.cached, required this.onOpen, required this.onAdd, required this.readOnly});

  final ProvidersSnapshot? snapshot;
  final CachedProviders? cached;
  final bool readOnly;
  final ValueChanged<String> onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final live = snapshot;
    final providers =
        cached?.rows ??
        [
          for (final p in live!.providers)
            CachedProvider(
              id: p.id,
              name: p.displayName,
              api: p.api,
              models: p.models.length,
              health: live.healthOf(p),
            ),
        ];
    final writable = !readOnly && (live?.writable ?? false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListPageCard(
          title: l10n.engineProvidersCustom,
          children: [
            for (final (i, p) in providers.indexed)
              FadeSlideIn(
                key: ValueKey(p.id),
                index: i,
                child: _ProviderRow(provider: p, onTap: readOnly ? null : () => onOpen(p.id)),
              ),
            ListPageRow(
              icon: AppIcons.add,
              iconColor: writable ? Theme.of(context).colorScheme.primary : null,
              spot: Spots.addProvider,
              subtitle: providers.isEmpty ? l10n.engineProvidersCompatibleHint : null,
              chevron: false,
              onTap: writable ? onAdd : null,
            ),
          ],
        ),
        if (live != null && !live.writable) FeatureNote(l10n.engineProvidersReadOnly),
      ],
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({required this.provider, required this.onTap});

  final CachedProvider provider;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final health = provider.health;
    final view = ProviderHealthView.of(health);
    final colors = DshColors.of(context);
    return Semantics(
      label: '${provider.name}，${view.label}',
      child: ListPageRow(
        leading: Monogram(provider.name),
        title: provider.name,
        subtitle: health != ProviderHealth.ready
            ? view.label
            : [
                if (provider.api case final api?) protocolLabel(api) else context.l10n.engineProviderConfiguredInWeb,
                if (provider.models > 0) context.l10n.engineProviderModels(provider.models),
              ].join(' · '),
        subtitleColor: switch (health) {
          ProviderHealth.missingKey => colors.warning,
          ProviderHealth.misconfigured => colors.danger,
          _ => null,
        },
        trailing: ProviderDot(view.tone),
        chevron: onTap != null,
        onTap: onTap,
      ),
    );
  }
}

/// For callers outside this page (the model sheet, onboarding).
void openProviders(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProvidersPage()));

/// A remote engine's catalog lists DeepSeek models (account or API Key).
bool catalogHasDeepSeek(ModelCatalog? catalog) =>
    catalog?.groups.any((g) => g.id.startsWith('deepseek') && g.models.isNotEmpty) ?? false;
