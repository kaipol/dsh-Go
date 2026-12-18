// Incoming app links (`dshgo://…`, the https landing
// links once App Links are verified) and files opened with / shared to the
// app, routed to the feature that owns them. Native side:
// android/.../links/LinksPlugin.kt (MethodChannel `dsh/links`).
//
// ── For features ────────────────────────────────────────────────────────────
//
//   final router = ref.read(linkRouterProvider);
//   final off = router.registerLinkHandler('forum', (uri) async {
//     … ;
//     return true; // took it; false → the calm 「无法打开这个链接」 toast
//   });
//   router.registerLinkHandler('forum/auth', …); // host + path prefix, longest wins
//   router.registerLinkHandler('example.com/s', (uri) async { … }); // HTTPS host + prefix
//   router.registerFileFallback((file) async { … }); // generic attachment files
//   off(); // unregister
//
//   router.context — a BuildContext under the home route (sheets, dialogs,
//   toasts), null while the home shell isn't on screen.
//
// Reserved hosts: `open` (a page of the app, links/page_links.dart) and
// the official market's plugin pages (`dshgo://go.dshtui.com/p/…`, links/plugin_links.dart).
//
// ── Delivery ────────────────────────────────────────────────────────────────
//
// - Every link and file is dispatched exactly once, including the one that
//   cold-started the app ([AppLinks.links] holds arrivals until its first
//   listener, the router; the native side marks the launch intent as taken).
// - Nothing is dispatched until [LinkHost] is on screen (it sits in the home
//   shell): links that arrive during the splash or onboarding wait.
// - A link with no matching handler waits until one registers, for up to
//   [LinkRouter.grace] after [LinkHost] first appears, then gets the toast.
//   So register at startup — in a widget or provider the home shell builds —
//   not when a page opens; that covers links that cold-start the app (e.g. a
//   browser sign-in that returns after Android killed the app).
// - After that window, unhandled links get the toast right away.
// - A handler that throws counts as `false`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/sessions_state.dart' show currentSessionProvider;
import 'link_router.dart';
import 'page_links.dart' show pageLinkResolverProvider, registerPageLinks;
import 'plugin_links.dart' show registerPluginLinks;

export 'link_router.dart';

/// Put it once inside the home route (the home shell's stack, next to the
/// notification host). It draws nothing: it gives the router its context and
/// shows the toast for links nobody takes.
class LinkHost extends ConsumerStatefulWidget {
  const LinkHost({super.key, this.registerAdditionalLinks});

  // UI-owned handlers are passed in so this links layer stays independent.
  final VoidCallback Function(LinkRouter router)? registerAdditionalLinks;

  @override
  ConsumerState<LinkHost> createState() => _LinkHostState();
}

class _LinkHostState extends ConsumerState<LinkHost> {
  late final LinkRouter _router;
  late final VoidCallback _offPlugins;
  late final VoidCallback _offPages;
  late final VoidCallback? _offAdditional;

  @override
  void initState() {
    super.initState();
    _router = ref.read(linkRouterProvider);
    // A plugin's page in the official market: its detail sheet.
    _offPlugins = registerPluginLinks(_router);
    // `dshgo://open/<page>`: the guide's links to the app's own pages.
    _offPages = registerPageLinks(
      _router,
      session: () => ref.read(currentSessionProvider),
      page: ref.read(pageLinkResolverProvider),
    );
    _offAdditional = widget.registerAdditionalLinks?.call(_router);
    // After the first frame: the home route is laid out before a sheet opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _router.attach(context, toast: _toast);
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _offPlugins();
    _offPages();
    _offAdditional?.call();
    _router.detach(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
