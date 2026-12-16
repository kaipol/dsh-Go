import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../l10n/l10n.dart';
import '../../state/android_features.dart' show operatingSystemProvider;
import '../shell/page_frame.dart';
import '../web/web_file_chooser.dart';
import '../web/web_view_guard.dart';
import 'zcode_handoff.dart';
import 'zcode_handoff_actions.dart';
import 'zcode_remote_downloads.dart';
import 'zcode_remote_link.dart';
import 'zcode_remote_link_store.dart';

/// Connects the app to an already-running ZCode desktop remote workspace.
/// This page does not implement DSH session or chat APIs.
class ZCodeRemotePage extends ConsumerStatefulWidget {
  const ZCodeRemotePage({super.key});

  @override
  ConsumerState<ZCodeRemotePage> createState() => _ZCodeRemotePageState();
}

class _ZCodeRemotePageState extends ConsumerState<ZCodeRemotePage> {
  final _input = TextEditingController();
  final _store = ZCodeRemoteLinkStore();
  ZCodeRemoteLink? _candidate;
  bool _remember = false;
  bool _restoring = true;
  bool _connecting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreRememberedLink());
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _restoreRememberedLink() async {
    if (ref.read(operatingSystemProvider) != 'android') {
      if (mounted) setState(() => _restoring = false);
      return;
    }
    try {
      final link = await _store.read();
      if (!mounted) return;
      setState(() {
        _remember = link != null;
        _candidate = link;
        _restoring = false;
      });
      // A remembered link is only a candidate. Connecting still requires an explicit tap.
    } on Object {
      if (!mounted) return;
      setState(() => _restoring = false);
      _message(context.l10n.zcodeRemoteSecureStorageReadFailed);
    }
  }

  void _message(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  void _offer(String raw) {
    final result = ZCodeRemoteLink.validate(raw);
    final link = result.link;
    final l10n = context.l10n;
    if (link == null) {
      _message(switch (result.status) {
        ZCodeRemoteLinkStatus.empty => l10n.zcodeRemotePasteFirst,
        ZCodeRemoteLinkStatus.unsupportedScheme => l10n.zcodeRemoteHttpsOnly,
        ZCodeRemoteLinkStatus.userInfo => l10n.zcodeRemoteUserInfoUnsupported,
        ZCodeRemoteLinkStatus.unsupportedHost => l10n.zcodeRemoteOfficialHostOnly,
        ZCodeRemoteLinkStatus.unsupportedPort => l10n.zcodeRemoteDefaultPortOnly,
        ZCodeRemoteLinkStatus.unsupportedPath => l10n.zcodeRemoteWorkspaceLinkOnly,
        ZCodeRemoteLinkStatus.malformed || ZCodeRemoteLinkStatus.valid => l10n.zcodeRemoteLinkInvalid,
      });
      return;
    }
    _input.clear();
    setState(() => _candidate = link);
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context)
        .push<String>(MaterialPageRoute<String>(builder: (_) => const _ZCodeQrScanner()));
    if (raw != null && mounted) _offer(raw);
  }

  Future<void> _setRemember(bool value) async {
    setState(() => _remember = value);
    if (!value) {
      try {
        await _store.clear();
      } on Object {
        if (mounted) setState(() => _remember = true);
        if (mounted) _message(context.l10n.zcodeRemoteSecureStorageClearFailed);
      }
    }
  }

  Future<void> _connect(ZCodeRemoteLink link, {bool persist = true}) async {
    if (_connecting) return;
    _connecting = true;
    if (persist && _remember) {
      try {
        await _store.write(link);
      } on Object {
        if (mounted) {
          setState(() => _remember = false);
          _message(context.l10n.zcodeRemoteSecureStorageWriteFailed);
        }
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => _ZCodeRemoteWorkspace(link: link)));
    _connecting = false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final android = ref.watch(operatingSystemProvider) == 'android';
    if (!android) {
      return AppPage.list(
        title: l10n.zcodeRemoteTitle,
        children: [ListTile(title: Text(l10n.zcodeRemoteAndroidOnly))],
      );
    }
    return AppPage.list(
      title: l10n.zcodeRemoteTitle,
      subtitle: Text(l10n.zcodeRemoteSubtitle),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.zcodeRemoteConnectDesktop),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _restoring ? null : () => unawaited(_scan()),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(l10n.zcodeRemoteScanDesktop),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _input,
                  keyboardType: TextInputType.url,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: l10n.zcodeRemotePasteLink,
                    hintText: 'https://zcode.z.ai/remote/v4…',
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: _offer,
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _restoring ? null : () => _offer(_input.text),
                  child: Text(l10n.zcodeRemoteRecognizeLink),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.zcodeRemoteRememberLink),
                  subtitle: Text(l10n.zcodeRemoteRememberHint),
                  value: _remember,
                  onChanged: _restoring ? null : (value) => unawaited(_setRemember(value)),
                ),
              ],
            ),
          ),
        ),
        if (_restoring)
          const Center(
            child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()),
          ),
        if (_candidate case final link?)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.zcodeRemoteRecognizedSession),
                  const SizedBox(height: 8),
                  Text(l10n.zcodeRemoteWorkspace(link.host)),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _connecting ? null : () => unawaited(_connect(link)),
                    icon: const Icon(Icons.open_in_browser),
                    label: Text(l10n.zcodeRemoteConfirmConnect),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ZCodeQrScanner extends StatefulWidget {
  const _ZCodeQrScanner();

  @override
  State<_ZCodeQrScanner> createState() => _ZCodeQrScannerState();
}

class _ZCodeQrScannerState extends State<_ZCodeQrScanner> {
  final _scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  late final Future<void> _initialize;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    _initialize = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? const MethodChannel('dsh/app').invokeMethod<void>('initializePairingScanner')
        : Future<void>.value();
  }

  @override
  void dispose() {
    unawaited(_scanner.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_reported || !mounted) return;
    final raw = capture.barcodes
        .map((code) => code.rawValue)
        .whereType<String>()
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (raw.isEmpty) return;
    _reported = true;
    unawaited(_scanner.stop());
    Navigator.of(context).pop(raw);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.zcodeRemoteScanTitle)),
      body: FutureBuilder<void>(
        future: _initialize,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text(l10n.zcodeRemoteScannerUnavailable));
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          return MobileScanner(
            controller: _scanner,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? l10n.zcodeRemoteCameraPermission
                      : l10n.zcodeRemoteScannerUnavailable,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ZCodeRemoteWorkspace extends StatefulWidget {
  const _ZCodeRemoteWorkspace({required this.link});

  final ZCodeRemoteLink link;

  @override
  State<_ZCodeRemoteWorkspace> createState() => _ZCodeRemoteWorkspaceState();
}

class _ZCodeRemoteWorkspaceState extends State<_ZCodeRemoteWorkspace> {
  final _downloads = ZCodeRemoteDownloads();
  late final WebViewGuard _guard = WebViewGuard(onGone: (_) => _rendererGone());
  late final WebFileChooser _files = WebFileChooser(
    canChoose: () => _canUpload,
    allowedUrl: widget.link.allowsNavigation,
  );
  late final AppLifecycleListener _lifecycle;
  WebViewController? _controller;
  Object _document = Object();
  String? _pageUrl;
  String? _error;
  bool _controllerReady = false;
  bool _ready = false;
  bool _rendererEnded = false;
  bool _downloadsReady = false;
  bool _routeVisible = true;
  bool _appHidden = false;

  bool get _canUpload =>
      _ready && !_rendererEnded && _routeVisible && _pageUrl != null && widget.link.allowsNavigation(_pageUrl);

  @override
  void initState() {
    super.initState();
    _appHidden = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden || AppLifecycleState.paused => true,
      _ => false,
    };
    _lifecycle = AppLifecycleListener(onHide: _hide, onShow: _show);
    unawaited(_start());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeVisible = TickerMode.valuesOf(context).enabled;
    _syncPause();
  }

  Future<void> _start() async {
    final controller = _controller = WebViewController(onPermissionRequest: (request) => unawaited(request.deny()));
    try {
      await Future.wait<void>([
        controller.setJavaScriptMode(JavaScriptMode.unrestricted),
        controller.setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) =>
                widget.link.allowsNavigation(request.url) ? NavigationDecision.navigate : NavigationDecision.prevent,
            onPageStarted: (url) {
              if (!mounted || _rendererEnded) return;
              _files.invalidate();
              _document = Object();
              _downloads.navigation(controller);
              if (!widget.link.allowsNavigation(url)) {
                _rendererGone(context.l10n.zcodeRemoteBlockedPage);
                return;
              }
              _pageUrl = url;
              setState(() => _ready = false);
            },
            onPageFinished: (url) {
              if (!mounted || _rendererEnded) return;
              if (!widget.link.allowsNavigation(url)) {
                _rendererGone(context.l10n.zcodeRemoteBlockedPage);
                return;
              }
              _pageUrl = url;
              setState(() {
                _ready = true;
                _error = null;
              });
            },
            onWebResourceError: (error) {
              if (mounted && error.isForMainFrame != false) _fail(context.l10n.zcodeRemoteLoadFailed);
            },
            onSslAuthError: (error) {
              unawaited(error.cancel());
              if (mounted) _fail(context.l10n.zcodeRemoteTlsFailed);
            },
            onHttpAuthRequest: (request) {
              request.onCancel();
              if (mounted) _fail(context.l10n.zcodeRemoteHttpAuthUnsupported);
            },
          ),
        ),
        _files.attach(controller),
      ]);
      final platform = controller.platform;
      if (platform is AndroidWebViewController) {
        await platform.setAllowFileAccess(false);
        await platform.setAllowContentAccess(false);
        await platform.setMixedContentMode(MixedContentMode.neverAllow);
        await platform.setGeolocationEnabled(false);
        final cookies = WebViewCookieManager().platform as AndroidWebViewCookieManager;
        await cookies.setAcceptThirdPartyCookies(platform, false);
      }
      if (!mounted || controller != _controller) return;
      await _guard.attach(controller, dark: Theme.of(context).brightness == Brightness.dark, textZoom: 100);
      if (!mounted || controller != _controller) return;
      setState(() => _controllerReady = true);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || controller != _controller || _rendererEnded) return;
      _downloadsReady = await _downloads.attach(controller, widget.link);
      if (!mounted || controller != _controller) return;
      if (!_downloadsReady) setState(() {});
      _pageUrl = widget.link.raw;
      await controller.loadRequest(widget.link.uri);
    } on Object {
      if (mounted) _fail(context.l10n.zcodeRemoteOpenFailed);
    }
  }

  void _syncPause() {
    if (_rendererEnded) return;
    unawaited(!_routeVisible || _appHidden ? _guard.pause() : _guard.resume());
  }

  void _hide() {
    _appHidden = true;
    _syncPause();
  }

  void _show() {
    _appHidden = false;
    _syncPause();
  }

  void _fail(String message) {
    if (!mounted || _rendererEnded) return;
    _files.invalidate();
    setState(() {
      _ready = false;
      _error = message;
    });
  }

  void _rendererGone([String? reason]) {
    if (!mounted || _rendererEnded) return;
    _files.invalidate();
    setState(() {
      _rendererEnded = true;
      _ready = false;
      _error = reason ?? context.l10n.zcodeRemoteRendererStopped;
    });
    final controller = _controller;
    if (controller != null) _downloads.detach(controller);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_guard.destroy()));
  }

  Future<void> _back() async {
    final controller = _controller;
    if (controller != null && !_rendererEnded && await controller.canGoBack()) {
      await controller.goBack();
      return;
    }
    if (!mounted) return;
    final l10n = context.l10n;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.zcodeRemoteReturnTitle),
        content: Text(l10n.zcodeRemoteReturnBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.zcodeRemoteStay)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.zcodeRemoteReturn)),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _retry() async {
    final controller = _controller;
    if (controller == null || _rendererEnded) return;
    _files.invalidate();
    setState(() {
      _error = null;
      _ready = false;
    });
    await controller.loadRequest(widget.link.uri);
  }

  @override
  void dispose() {
    _files.dispose();
    final controller = _controller;
    if (controller != null) {
      _downloads.detach(controller);
      if (!_rendererEnded) WebViewGuard.release(controller);
    }
    _guard.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_back());
    },
    child: Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        leading: BackButton(onPressed: _back),
        title: Text(context.l10n.zcodeRemoteTitle),
        actions: [
          if (_controller case final controller? when _ready)
            ZCodeHandoffActions(
              page: () => _document,
              readSelection: () async =>
                  decodeZCodeSelection(await controller.runJavaScriptReturningResult(workspaceAction(widget.link))),
              insertDraft: (text) async =>
                  _canUpload &&
                  !_appHidden &&
                  await controller.runJavaScriptReturningResult(workspaceAction(widget.link, draft: text)) == true,
            ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_controllerReady && !_rendererEnded && _controller != null) WebViewWidget(controller: _controller!),
          if (_error case final error?)
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error, textAlign: TextAlign.center),
                      if (!_rendererEnded) ...[
                        const SizedBox(height: 12),
                        FilledButton(onPressed: () => unawaited(_retry()), child: Text(context.l10n.zcodeRemoteRetry)),
                      ],
                    ],
                  ),
                ),
              ),
            )
          else if (!_ready)
            const SafeArea(child: Center(child: CircularProgressIndicator())),
          if (_ready && !_downloadsReady)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: SafeArea(
                child: Material(
                  elevation: 2,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(context.l10n.zcodeRemoteNativeDownloadsUnavailable),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
