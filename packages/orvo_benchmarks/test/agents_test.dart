// The checks of the agent benchmark (agents/), tried on code that is right
// and on code with the usual mistakes: a task that no library can pass, or
// that a wrong solution passes, measures nothing.
import 'package:test/test.dart';

import '../agents/check.dart' as agents;
import '../agents/tasks/like/checks.dart' as like;
import '../agents/tasks/like/reference/bloc.dart' as like_bloc;
import '../agents/tasks/like/reference/orvo.dart' as like_orvo;
import '../agents/tasks/like/reference/riverpod.dart' as like_riverpod;
import '../agents/tasks/like/reference/wrong.dart' as like_wrong;
import '../agents/tasks/outbox/checks.dart' as outbox;
import '../agents/tasks/outbox/reference/bloc.dart' as outbox_bloc;
import '../agents/tasks/outbox/reference/orvo.dart' as outbox_orvo;
import '../agents/tasks/outbox/reference/riverpod.dart' as outbox_riverpod;
import '../agents/tasks/outbox/reference/wrong.dart' as outbox_wrong;
import '../agents/tasks/pay/checks.dart' as pay;
import '../agents/tasks/pay/reference/bloc.dart' as pay_bloc;
import '../agents/tasks/pay/reference/orvo.dart' as pay_orvo;
import '../agents/tasks/pay/reference/riverpod.dart' as pay_riverpod;
import '../agents/tasks/pay/reference/wrong.dart' as pay_wrong;
import '../agents/tasks/search/checks.dart' as search;
import '../agents/tasks/search/reference/bloc.dart' as search_bloc;
import '../agents/tasks/search/reference/orvo.dart' as search_orvo;
import '../agents/tasks/search/reference/riverpod.dart' as search_riverpod;
import '../agents/tasks/search/reference/wrong.dart' as search_wrong;

void main() {
  final right = <String, agents.Checks>{
    'search, orvo': search.checks(search_orvo.createFeature),
    'search, riverpod': search.checks(search_riverpod.createFeature),
    'search, bloc': search.checks(search_bloc.createFeature),
    'pay, orvo': pay.checks(pay_orvo.createFeature),
    'pay, riverpod': pay.checks(pay_riverpod.createFeature),
    'pay, bloc': pay.checks(pay_bloc.createFeature),
    'like, orvo': like.checks(like_orvo.createFeature),
    'like, riverpod': like.checks(like_riverpod.createFeature),
    'like, bloc': like.checks(like_bloc.createFeature),
    'outbox, orvo': outbox.checks(outbox_orvo.createFeature),
    'outbox, riverpod': outbox.checks(outbox_riverpod.createFeature),
    'outbox, bloc': outbox.checks(outbox_bloc.createFeature),
  };
  for (final MapEntry(key: name, value: checks) in right.entries) {
    test('right: $name passes every check', () async {
      final results = await agents.runChecks(checks);
      expect({
        for (final MapEntry(:key, :value) in results.entries) key: ?value,
      }, isEmpty);
    });
  }

  final wrong = <String, (agents.Checks, Set<String>)>{
    'search': (
      search.checks(search_wrong.createFeature),
      {
        'a late answer does not replace a newer one',
        'an old answer does not end the loading of the newer search',
        'an emptied box stays empty',
        'the error of an old search is not shown',
      },
    ),
    'pay': (
      pay.checks(pay_wrong.createFeature),
      {
        'two taps in a row charge once',
        'a tap while the payment runs is ignored',
      },
    ),
    'like': (
      like.checks(like_wrong.createFeature),
      {
        'a refusal does not change another post',
        'a refusal does not change a post that is on its way',
        'the last of two quick taps wins',
      },
    ),
    'outbox': (
      outbox.checks(outbox_wrong.createFeature),
      {
        'a connection that comes and goes sends once',
        'a broken connection loses nothing',
        'written while others are sent: stays in order',
      },
    ),
  };
  for (final MapEntry(key: name, value: (checks, mistakes)) in wrong.entries) {
    test('wrong: $name fails exactly the checks of its mistakes', () async {
      final results = await agents.runChecks(checks);
      expect({
        for (final MapEntry(:key, :value) in results.entries)
          if (value != null) key,
      }, mistakes);
    });
  }
}
