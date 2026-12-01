// Turns a macOS `sample` report of an AOT binary into a per-source-line
// profile, using the DWARF debug info saved at compile time.
//
//   dart run tool/symbolize.dart <debug-info> <sample-report> <instructions>
//       [top] [filter]
//
// <instructions> is the `isolate_instructions` address (hex) printed in the
// target's DWARF stack trace header. With [filter], every sampled address of
// matching functions is listed instead, for reading disassembly.
import 'dart:io';

import 'package:native_stack_traces/native_stack_traces.dart';

void main(List<String> args) {
  if (args.length < 3) {
    stderr.writeln(
      'usage: symbolize.dart <debug-info> <sample-report> <instructions> '
      '[top] [filter]',
    );
    exit(64);
  }
  final dwarf = Dwarf.fromFile(args[0]);
  if (dwarf == null) {
    stderr.writeln('no DWARF information in ${args[0]}');
    exit(1);
  }
  final instructions = int.parse(args[2], radix: 16);
  final top = args.length > 3 ? int.parse(args[3]) : 30;
  final filter = args.length > 4 ? args[4] : null;

  final lines = File(args[1]).readAsLinesSync();
  // `sample` lists self time per address in this section.
  final start = lines.indexWhere((l) => l.startsWith('Sort by top of stack'));
  if (start < 0) {
    stderr.writeln('no "Sort by top of stack" section in ${args[1]}');
    exit(1);
  }
  final sampleLine = RegExp(r'\[0x([0-9a-f]+)\]\s+(\d+)');
  final byName = <String, int>{};
  final byAddress = <(int, int, String)>[];
  var total = 0;
  for (final line in lines.skip(start + 1)) {
    final match = sampleLine.firstMatch(line);
    if (match == null) continue;
    final address = int.parse(match[1]!, radix: 16);
    final count = int.parse(match[2]!);
    if (address < instructions) continue; // Not Dart code.
    final offset = address - instructions;
    final frames = PCOffset(
      offset,
      InstructionsSection.isolate,
    ).callInfoFrom(dwarf, includeInternalFrames: true)?.toList();
    final name = frames == null || frames.isEmpty
        ? '?'
        : frames
              .map((f) => f is DartCallInfo ? '${f.function}:${f.line}' : '$f')
              .join(' <- ');
    byName[name] = (byName[name] ?? 0) + count;
    total += count;
    if (filter != null && name.contains(filter)) {
      byAddress.add((offset, count, name));
    }
  }

  if (filter != null) {
    byAddress.sort((a, b) => a.$1 - b.$1);
    for (final (offset, count, name) in byAddress) {
      print('0x${offset.toRadixString(16)} $count $name');
    }
    return;
  }
  final sorted = byName.entries.toList()..sort((a, b) => b.value - a.value);
  for (final entry in sorted.take(top)) {
    final percent = (100 * entry.value / total).toStringAsFixed(1);
    print('${percent.padLeft(5)}%  ${entry.key}');
  }
}
