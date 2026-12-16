// What each Android feature needs on the phone, the makers' switch order,
// the restriction steps, and the first-run picks kept across a launch.

import 'package:dsh_app/phone/phone_channel.dart';
import 'package:dsh_app/state/access_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

const _items = AccessItem.values;

void main() {
  group('the makers’ switches', () {
    test('vivo and Xiaomi add background, auto-start and pop-up; other named makers share one switch', () {
      for (final vendor in ['vivo', 'xiaomi']) {
        expect(vendorSwitches[vendor], [AccessItem.vendorBackground, AccessItem.autostart, AccessItem.popup]);
      }
      for (final vendor in ['huawei', 'honor', 'oppo']) {
        expect(vendorSwitches[vendor], [AccessItem.vendorBackground], reason: vendor);
      }
      expect(vendorSwitches['samsung'], isNull);
    });

    test('only app settings and battery use system dialogs', () {
      expect([for (final item in _items) ?item.vendorWire], ['background', 'autostart', 'popup']);
      expect([for (final item in _items) if (item.dialogOn()) item], [AccessItem.storage, AccessItem.battery]);
    });
  });

  group('feature → items', () {
    test('vivo', () {
      expect(accessItemsFor(AccessFeature.files, 'vivo'), [AccessItem.storage]);
      expect(accessItemsFor(AccessFeature.phone, 'vivo'), [
        AccessItem.notifications,
        AccessItem.accessibility,
        AccessItem.popup,
      ]);
      expect(accessItemsFor(AccessFeature.background, 'vivo'), [
        AccessItem.notifications,
        AccessItem.battery,
        AccessItem.vendorBackground,
        AccessItem.autostart,
      ]);
    });

    test('other makers and stock Android', () {
      expect(accessItemsFor(AccessFeature.phone, null), [AccessItem.notifications, AccessItem.accessibility]);
      expect(accessItemsFor(AccessFeature.background, null), [AccessItem.notifications, AccessItem.battery]);
      expect(accessItemsFor(AccessFeature.background, 'huawei'), [
        AccessItem.notifications,
        AccessItem.battery,
        AccessItem.vendorBackground,
      ]);
      expect(accessItemsFor(AccessFeature.phone, 'oppo'), [AccessItem.notifications, AccessItem.accessibility]);
    });

    test('the walk lists each needed item once', () {
      expect(accessWalk(AccessFeature.values, 'vivo'), _items);
      expect(accessWalk({AccessFeature.phone, AccessFeature.background}, 'xiaomi'), [
        AccessItem.notifications,
        AccessItem.battery,
        AccessItem.vendorBackground,
        AccessItem.autostart,
        AccessItem.accessibility,
        AccessItem.popup,
      ]);
      expect(accessWalk({AccessFeature.phone}, null), [AccessItem.notifications, AccessItem.accessibility]);
      expect(accessWalk(const [], 'vivo'), isEmpty);
    });
  });

  group('readings and states', () {
    test('read from the phone; null when it cannot tell', () {
      expect(
        accessStateOf(AccessItem.notifications, readingsWith(offPhone, notifications: true), const {}),
        AccessState.on,
      );
      expect(accessStateOf(AccessItem.storage, offPhone, const {}), AccessState.off);
      expect(accessStateOf(AccessItem.notifications, const AccessReadings(), const {}), isNull);
    });

    test('a maker switch is only visited when the person says it is set', () {
      expect(accessStateOf(AccessItem.autostart, offPhone, const {}), AccessState.unknown);
      expect(accessStateOf(AccessItem.autostart, offPhone, {AccessItem.autostart}), AccessState.visited);
      expect(accessStateOf(AccessItem.popup, const AccessReadings(), const {}), AccessState.unknown);
      expect(AccessState.visited.settled, isTrue);
      expect(AccessState.unknown.settled, isFalse);
      expect(AccessState.off.settled, isFalse);
    });
  });

  group('restricted settings', () {
    int? step(
      RestrictedSettingsState? state, {
      bool mayNeed = true,
      bool tried = false,
      bool was = false,
      bool info = false,
    }) => restrictedStep(
      state: state,
      mayNeed: mayNeed,
      tried: tried,
      wasRestricted: was,
      appInfoVisited: info,
    );

    test('uses the system state when available', () {
      expect(step(RestrictedSettingsState.guarded), 1);
      expect(step(RestrictedSettingsState.acknowledged), 2);
      expect(step(RestrictedSettingsState.clear, was: true), 3);
      expect(step(RestrictedSettingsState.clear, tried: true), isNull);
    });

    test('only shows the path after a failed trip when the device may require it', () {
      expect(step(null), isNull);
      expect(step(null, tried: true), 2);
      expect(step(null, tried: true, info: true), 3);
      expect(step(null, tried: true, mayNeed: false), isNull);
      expect(const PhoneDevice(restricted: RestrictedSettingsState.clear, sdkInt: 34, sideloaded: true).mayNeedRestrictedSettings, isFalse);
      expect(const PhoneDevice(restricted: RestrictedSettingsState.guarded, sideloaded: false).mayNeedRestrictedSettings, isTrue);
    });
  });

  group('first-run state', () {
    Future<ProviderContainer> container() async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(accessSetupProvider);
      c.read(accessVisitedProvider);
      await Future<void>.delayed(Duration.zero);
      return c;
    }

    test('features and skipped items survive a launch', () async {
      SharedPreferences.setMockInitialValues({});
      var c = await container();
      expect(c.read(accessSetupProvider).loaded, isTrue);
      expect(c.read(accessSetupProvider).features, isNull);

      await c.read(accessSetupProvider.notifier).choose({AccessFeature.phone, AccessFeature.background});
      await c.read(accessSetupProvider.notifier).skip(AccessItem.popup);
      final prefs = await SharedPreferences.getInstance();
      c = await container();
      expect(c.read(accessSetupProvider).features, {AccessFeature.phone, AccessFeature.background});
      expect(c.read(accessSetupProvider).skipped, {AccessItem.popup});

      await c.read(accessSetupProvider.notifier).clear();
      expect(prefs.getString(AccessSetupController.prefsKey), isNull);
    });

    test('the makers’ switches the person said are set survive a launch', () async {
      SharedPreferences.setMockInitialValues({});
      var c = await container();
      await c.read(accessVisitedProvider.notifier).mark(AccessItem.autostart);
      c = await container();
      expect(c.read(accessVisitedProvider), {AccessItem.autostart});
    });
  });
}
