import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tests can override the operating system when exercising native features.
final operatingSystemProvider = Provider<String>((ref) => Platform.operatingSystem);

final androidSystemFeaturesProvider = Provider<bool>(
  (ref) => androidSystemFeaturesOn(ref.watch(operatingSystemProvider)),
);

bool androidSystemFeaturesOn(String os) => os == 'android';
