import 'dart:async';

import '../../check.dart';
import 'spec.dart';

class _Api implements LikeApi {
  /// What the server has.
  final liked = <String>{};
  final calls = <({String post, bool liked, Completer<void> done})>[];

  @override
  Future<void> setLiked(String post, bool liked) {
    final call = (post: post, liked: liked, done: Completer<void>());
    calls.add(call);
    return call.done.future;
  }

  Future<void> accept(int i) {
    final call = calls[i];
    call.liked ? liked.add(call.post) : liked.remove(call.post);
    call.done.complete();
    return wait();
  }

  Future<void> refuse(int i) {
    calls[i].done.completeError(StateError('refused'));
    return wait();
  }

  /// Accepts every call, also those that follow, the newest first: answers
  /// can arrive in any order.
  Future<void> acceptAll() async {
    for (var round = 0; round < 10; round++) {
      for (var i = calls.length - 1; i >= 0; i--) {
        if (!calls[i].done.isCompleted) await accept(i);
      }
      await wait();
    }
  }
}

Checks checks(LikeFeature Function(LikeApi api) create) {
  Future<void> Function() check(
    Future<void> Function(_Api api, LikeFeature f) body,
  ) => () async {
    final api = _Api();
    final feature = create(api);
    await body(api, feature);
    await feature.dispose();
  };
  return {
    'a like shows at once': check((api, f) async {
      expect(f.isLiked('a'), false, 'liked before');
      f.toggle('a');
      await wait();
      expect(f.isLiked('a'), true, 'liked before the answer');
      expect(f.likedCount, 1, 'count before the answer');
      await api.acceptAll();
      expect(f.isLiked('a'), true, 'liked');
      expect(api.liked.toList(), ['a'], 'the server has');
    }),
    'a like can be taken back': check((api, f) async {
      f.toggle('a');
      await wait();
      await api.acceptAll();
      f.toggle('a');
      await wait();
      expect(f.isLiked('a'), false, 'liked before the answer');
      await api.acceptAll();
      expect(f.likedCount, 0, 'count');
      expect(api.liked.toList(), <String>[], 'the server has');
    }),
    'a refused like goes back': check((api, f) async {
      f.toggle('a');
      await wait();
      await api.refuse(0);
      expect(f.isLiked('a'), false, 'liked');
      expect(f.likedCount, 0, 'count');
      expect(f.error != null, true, 'has an error');
    }),
    'a refusal does not change another post': check((api, f) async {
      f.toggle('a');
      await wait();
      f.toggle('b');
      await wait();
      expect(api.calls.length, 2, 'both are on their way');
      await api.accept(1);
      await api.refuse(0);
      expect(f.isLiked('a'), false, 'a is liked');
      expect(f.isLiked('b'), true, 'b is liked');
      expect(f.likedCount, 1, 'count');
    }),
    'a refusal does not change a post that is on its way': check((
      api,
      f,
    ) async {
      f.toggle('a');
      await wait();
      f.toggle('b');
      await wait();
      await api.refuse(0);
      expect(f.isLiked('a'), false, 'a is liked');
      expect(f.isLiked('b'), true, 'b is liked');
      await api.acceptAll();
      expect(f.isLiked('b'), true, 'b is liked at the end');
    }),
    'the last of two quick taps wins': check((api, f) async {
      f.toggle('a');
      await wait();
      f.toggle('a');
      await wait();
      expect(f.isLiked('a'), false, 'liked after two taps');
      await api.acceptAll();
      expect(f.isLiked('a'), false, 'liked at the end');
      expect(api.liked.contains('a'), false, 'the server has the like');
    }),
  };
}
