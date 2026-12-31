/// orvo_lint: lint rules, quick fixes and an assist for orvo, as an
/// analysis server plugin. Enable it in `analysis_options.yaml`:
///
/// ```yaml
/// plugins:
///   orvo_lint: ^1.5.0
/// ```
library;

import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/fixes.dart';
import 'src/rules.dart';

/// The plugin the analysis server loads.
final plugin = OrvoLintPlugin();

/// Registers orvo's rules, fixes and assist.
class OrvoLintPlugin extends Plugin {
  @override
  String get name => 'orvo_lint';

  @override
  void register(PluginRegistry registry) {
    registry
      ..registerWarningRule(WatchInEventHandler())
      ..registerWarningRule(DefinitionInBuild())
      ..registerWarningRule(MissingCancelSignal())
      ..registerWarningRule(AsyncDataOnlySwitch())
      ..registerWarningRule(InlineSelect())
      ..registerWarningRule(RefreshWithoutWait())
      ..registerWarningRule(SideEffectInDerived())
      ..registerWarningRule(WatchFieldInLoad())
      ..registerWarningRule(ActionWithoutPolicy())
      ..registerFixForRule(WatchInEventHandler.code, UseRead.new)
      ..registerFixForRule(MissingCancelSignal.code, PassCancelSignal.new)
      ..registerFixForRule(ActionWithoutPolicy.code, AddPolicy.new)
      ..registerFixForRule(RefreshWithoutWait.code, UseRefresh.new)
      ..registerAssist(ConvertToOrvoWidget.new);
  }
}
