// Async scenarios written with each library, side by side (ADR-0013): the
// evidence behind the "async correctness" row of docs/VISION.md and the
// "Gerçek iptal" and "Mutation concurrency" rows of the gap matrix.
//
// Each test states what it shows; a competitor's result is asserted as it
// is today, so a fix upstream makes the test fail and the docs get updated.
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:orvo/core.dart';
import 'package:riverpod/experimental/mutation.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

/// An I/O operation that finishes when [finish] is called, or stops when
/// [abort] is called (like an HTTP request with an abort hook).
final class FakeRequest {
  FakeRequest(this.id);
  final int id;
  final _done = Completer<String>();
  bool aborted = false;

  Future<String> get response => _done.future;
  void finish() => _done.complete('result $id');
  void abort() {
    aborted = true;
    _done.completeError(StateError('aborted'));
  }
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

final class LoadBloc extends Bloc<int, String> {
  LoadBloc(this.requests, this.resumed) : super('') {
    on<int>((id, emit) async {
      final request = FakeRequest(id);
      requests.add(request);
      // bloc's Emitter has no cancel callback to hook `request.abort` to;
      // the handler can only poll `emit.isDone` after the await.
      final result = await request.response;
      resumed.add(id);
      emit(result);
    }, transformer: restartable());
  }

  final List<FakeRequest> requests;
  final List<int> resumed;
}

final class SaveCubit extends Cubit<int> {
  SaveCubit(this.started) : super(0);
  final List<int> started;
  final _gate = Completer<void>();

  Future<void> save(int id) async {
    started.add(id);
    await _gate.future;
    emit(id);
  }

  void finish() => _gate.complete();
}

void main() {
  group('superseding an in-flight request with a restart policy', () {
    test('orvo aborts its I/O at the moment it is superseded', () async {
      final requests = <FakeRequest>[];
      final resumed = <int>[];
      final load = action((ref, int id) async {
        final request = FakeRequest(id);
        requests.add(request);
        ref.cancelSignal.onCancel(request.abort);
        final result = await request.response;
        resumed.add(id);
        return result;
      }, concurrency: Concurrency.restart);
      final container = OrvoContainer();
      addTearDown(container.dispose);

      final first = container.run(load, 1);
      final second = container.run(load, 2);

      expect(requests[0].aborted, isTrue);
      requests[1].finish();
      expect(await first, isNull);
      expect(await second, 'result 2');
      expect(resumed, [2], reason: 'the superseded run never resumed');
    });

    test('bloc 9.2.1 + bloc_concurrency restartable(): the I/O keeps running '
        'and the superseded handler resumes when it finishes', () async {
      final requests = <FakeRequest>[];
      final resumed = <int>[];
      final bloc = LoadBloc(requests, resumed);
      addTearDown(bloc.close);

      bloc
        ..add(1)
        ..add(2);
      await settle();

      expect(requests, hasLength(2));
      expect(requests[0].aborted, isFalse, reason: 'nothing can abort it');
      requests[0].finish();
      requests[1].finish();
      await settle();
      expect(resumed, [1, 2], reason: 'the superseded handler ran on');
      // Its emit was ignored, so the final state is still correct.
      expect(bloc.state, 'result 2');
    });
  });

  group('a double tap on "save" with a drop policy', () {
    test('orvo: Concurrency.drop runs the work once', () async {
      final started = <int>[];
      final gate = Completer<void>();
      final save = action((ref, int id) async {
        started.add(id);
        await gate.future;
        return id;
      }, concurrency: Concurrency.drop);
      final container = OrvoContainer();
      addTearDown(container.dispose);

      final first = container.run(save, 1);
      final second = container.run(save, 2);
      gate.complete();

      expect(await first, 1);
      expect(await second, isNull, reason: 'dropped');
      expect(started, [1]);
    });

    test('riverpod 3.5.0 Mutation: no concurrency policy, the work runs '
        'twice ("mutations do not restrict concurrent calls", '
        'mutations.dart:282)', () async {
      final started = <int>[];
      final gate = Completer<void>();
      final save = Mutation<int>();
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final first = save.run(container, (tsx) async {
        started.add(1);
        await gate.future;
        return 1;
      });
      final second = save.run(container, (tsx) async {
        started.add(2);
        await gate.future;
        return 2;
      });
      gate.complete();
      await Future.wait([first, second]);

      expect(started, [1, 2]);
    });

    test('bloc 9.2.1 Cubit: transformers exist only for Bloc events, so a '
        'Cubit method runs twice', () async {
      final started = <int>[];
      final cubit = SaveCubit(started);
      addTearDown(cubit.close);

      final first = cubit.save(1);
      final second = cubit.save(2);
      cubit.finish();
      await Future.wait([first, second]);

      expect(started, [1, 2]);
    });
  });
}
