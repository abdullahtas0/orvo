// The orvo DevTools extension: live dependency graph, node values and an
// event timeline with causes. Build it into the orvo package with
//   dart run devtools_extensions build_and_copy \
//     --source=. --dest=../orvo/extension/devtools
import 'package:devtools_extensions/devtools_extensions.dart';
import 'package:flutter/widgets.dart';
import 'package:orvo/orvo.dart';

import 'src/vm_client.dart';
import 'src/inspector.dart';
import 'src/state.dart';

void main() {
  runApp(
    DevToolsExtension(
      child: OrvoScope(
        name: 'orvo DevTools extension',
        overrides: [client.overrideWithValue(VmInspectorClient())],
        child: const InspectorPage(),
      ),
    ),
  );
}
