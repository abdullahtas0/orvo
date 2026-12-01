# orvo DevTools extension (source)

The DevTools tab for `package:orvo`: the live dependency graph of each
`OrvoScope` (debug builds), node values and freshness, and an event timeline
where selecting an event shows the chain of changes back to the write that
caused it.

The built extension ships inside the orvo package at
`packages/orvo/extension/devtools`. Rebuild it after changing this source:

```sh
dart run devtools_extensions build_and_copy --source=. --dest=../orvo/extension/devtools
dart run devtools_extensions validate --package=../orvo
```

Develop against a running app with the simulated DevTools environment:

```sh
flutter run -d chrome --dart-define=use_simulated_environment=true
```

Protocol (app side: `packages/orvo/lib/src/devtools/bridge.dart`):
`ext.orvo.containers`, `ext.orvo.snapshot`, `ext.orvo.setStreaming`, and
`orvo:events` extension events. Tests run against the real bridge in-process
(`test/inspector_test.dart`) and over a real VM service
(`packages/orvo/test/devtools/protocol_test.dart`).
