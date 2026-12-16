import 'package:dsh_app/state/sessions_state.dart' show localWorkspaceDir;
import 'package:dsh_app/ui/workspace/workspace_format.dart' show displayPath, localHome;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('local session paths stay inside the Android Linux guest', () {
    expect(localHome, '/root');
    expect(localWorkspaceDir, '/root/workspace');
    expect(displayPath(localWorkspaceDir, local: true), '~/workspace');
    expect(displayPath(localWorkspaceDir, local: false), '/root/workspace');
  });
}
