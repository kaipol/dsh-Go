// LinkRouter's generic file fallback sends opened files to the composer,
// while non-file links keep their own routing and toast behavior.

import 'dart:async';

import 'package:dsh_app/links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the generic file fallback handles files and leaves links to the router', (tester) async {
    final links = StreamController<Uri>();
    final router = LinkRouter(links.stream, grace: Duration.zero);
    addTearDown(() {
      router.dispose();
      unawaited(links.close());
    });
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final toasts = <String>[];
    router.attach(tester.element(find.byType(SizedBox)), toast: toasts.add);

    final files = <Uri>[];
    final off = router.registerFileFallback((uri) async {
      files.add(uri);
      return true;
    });
    await tester.pump();

    links
      ..add(Uri.file('/c/links/1/读书笔记.dshgo'))
      ..add(Uri.file('/c/links/2/notes.md'))
      ..add(Uri.file('/c/links/3/README'));
    await tester.pump();
    expect(files.map((uri) => uri.pathSegments.last), ['读书笔记.dshgo', 'notes.md', 'README']);
    expect(toasts, isEmpty);

    // Links are not files: the fallback never sees them.
    links.add(Uri.parse('dshgo://nowhere'));
    await tester.pump();
    expect(files, hasLength(3));
    expect(toasts, ['无法打开这个链接']);

    off();
    links.add(Uri.file('/c/links/4/a.bin'));
    await tester.pump();
    expect(files, hasLength(3));
    expect(toasts.last, '无法打开这个文件');
  });

  testWidgets('a fallback that declines gets the toast', (tester) async {
    final links = StreamController<Uri>();
    final router = LinkRouter(links.stream, grace: Duration.zero);
    addTearDown(() {
      router.dispose();
      unawaited(links.close());
    });
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final toasts = <String>[];
    router.attach(tester.element(find.byType(SizedBox)), toast: toasts.add);
    router.registerFileFallback((uri) async => false);
    links.add(Uri.file('/c/links/1/a.bin'));
    await tester.pump();
    expect(toasts, ['无法打开这个文件']);
  });
}
