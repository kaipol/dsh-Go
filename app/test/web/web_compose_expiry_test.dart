// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';

import 'package:dsh_app/ui/web/web_target.dart';
import 'package:dsh_app/ui/web/web_view_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../chat/support/harness.dart';
import 'support/fake_webview.dart';

void main() {
  for (final attached in [false, true]) {
    final ready = attached ? 'loading page finishes' : 'page attaches';
    testWidgets('Android preserves queued compose after timeout when $ready', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final platform = FakeWebViewPlatform();
      WebViewPlatform.instance = platform;
      final link = DshWebLink();
      Future<void> mount() async {
        await tester.pumpWidget(
          testApp(WebViewPage(url: Uri.parse('http://127.0.0.1:3080/'), title: 'DSH', dshWeb: true, link: link)),
        );
        for (var i = 0; i < 20 && platform.controller.loads.isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        expect(platform.controller.loads, isNotEmpty);
      }

      if (attached) await mount();
      await link.open(const DshWebTarget(newSession: true));
      const text = 'queued synthetic draft';
      final response = link.compose(text);
      await tester.pump();
      await tester.pump(const Duration(seconds: 31));
      expect((await response).text, false);
      if (!attached) await mount();
      platform.controller.finish();
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      const prefix = 'window.__dshAppCompose && window.__dshAppCompose(';
      final emitted = platform.controller.scripts.where((s) => s.startsWith(prefix)).toList();
      expect(emitted, hasLength(1));
      final draft = jsonDecode(emitted.single.substring(prefix.length, emitted.single.length - 2)) as Map;
      expect(draft, {'text': text, 'files': []});
      expect(platform.controller.scripts.where((s) => s.startsWith('window.__dshAppOpen &&')), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });
  }
}
