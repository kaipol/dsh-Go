import 'package:dsh_remote/dsh_remote.dart' show GatewayException, GatewayPairLink;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import 'computers_state.dart';

enum PairingStep { awaitingLink, confirming, pairing, done, failed }

@immutable
class PairingFlowState {
  const PairingFlowState({this.step = PairingStep.awaitingLink, this.link, this.computer, this.error});

  final PairingStep step;
  final GatewayPairLink? link;
  final PairedComputer? computer;
  final String? error;
}

final remotePairingProvider = NotifierProvider.autoDispose<PairingFlowController, PairingFlowState>(
  PairingFlowController.new,
);

class PairingFlowController extends Notifier<PairingFlowState> {
  int _epoch = 0;

  @override
  PairingFlowState build() {
    ref.onDispose(() => _epoch++);
    return const PairingFlowState();
  }

  bool _current(int epoch) => ref.mounted && epoch == _epoch;

  void _fail(int epoch, String error) {
    if (!_current(epoch)) return;
    state = PairingFlowState(step: PairingStep.failed, error: error);
  }

  Future<void> submitComputerLink(String text) async {
    if (state.step != PairingStep.awaitingLink) return;
    final epoch = ++_epoch;
    final link = GatewayPairLink.tryParse(text);
    if (link == null) {
      _fail(epoch, appL10n.computerPairErrNotLink);
      return;
    }
    state = PairingFlowState(step: PairingStep.confirming, link: link);
  }

  Future<void> confirm() async {
    final link = state.link;
    if (state.step != PairingStep.confirming || link == null) return;
    final epoch = ++_epoch;
    state = PairingFlowState(step: PairingStep.pairing, link: link);
    try {
      final computer = await ref.read(computersProvider.notifier).pair(link);
      if (_current(epoch)) state = PairingFlowState(step: PairingStep.done, computer: computer);
    } on GatewayException catch (error) {
      _fail(epoch, switch (error.code) {
        'expired' => appL10n.computerPairErrExpired,
        'unreachable' || 'timeout' || 'closed' => appL10n.computerPairErrUnreachable,
        _ => appL10n.computerPairErrRefused,
      });
    } catch (_) {
      _fail(epoch, appL10n.computerPairErrRefused);
    }
  }

  void restart() {
    _epoch++;
    state = const PairingFlowState();
  }
}
