import 'dart:async';

import '../../check.dart';
import 'spec.dart';

class _Api implements SearchApi {
  final requests = <String>[];
  final _answers = <String, Completer<List<String>>>{};

  @override
  Future<List<String>> search(String text) {
    requests.add(text);
    return (_answers[text] = Completer()).future;
  }

  Future<void> answer(String text) {
    _answers[text]!.complete(['$text 1', '$text 2']);
    return wait();
  }

  Future<void> fail(String text) {
    _answers[text]!.completeError(StateError('server'));
    return wait();
  }
}

Checks checks(SearchFeature Function(SearchApi api) create) {
  Future<void> Function() check(
    Future<void> Function(_Api api, SearchFeature f) body,
  ) => () async {
    final api = _Api();
    final feature = create(api);
    await body(api, feature);
    await feature.dispose();
  };
  return {
    'searches once after a pause': check((api, f) async {
      f.type('f');
      await wait(30);
      f.type('fl');
      await wait(30);
      f.type('flu');
      await wait(60);
      expect(api.requests, <String>[], 'requests during the pause');
      await wait(120);
      expect(api.requests, ['flu'], 'requests');
      expect(f.loading, true, 'loading');
      await api.answer('flu');
      expect(f.results, ['flu 1', 'flu 2'], 'results');
      expect(f.loading, false, 'loading after the answer');
    }),
    'a late answer does not replace a newer one': check((api, f) async {
      f.type('a');
      await wait(180);
      f.type('ab');
      await wait(180);
      await api.answer('ab');
      await api.answer('a');
      expect(f.results, ['ab 1', 'ab 2'], 'results');
      expect(f.loading, false, 'loading');
    }),
    'an old answer does not end the loading of the newer search': check((
      api,
      f,
    ) async {
      f.type('a');
      await wait(180);
      f.type('ab');
      await wait(180);
      await api.answer('a');
      expect(f.loading, true, 'loading');
      expect(f.results, <String>[], 'results');
      await api.answer('ab');
      expect(f.results, ['ab 1', 'ab 2'], 'results');
    }),
    'earlier results stay while loading': check((api, f) async {
      f.type('a');
      await wait(180);
      await api.answer('a');
      f.type('ab');
      await wait(180);
      expect(f.results, ['a 1', 'a 2'], 'results while loading');
      expect(f.loading, true, 'loading');
      await api.answer('ab');
    }),
    'an emptied box stays empty': check((api, f) async {
      f.type('a');
      await wait(180);
      f.type('');
      await wait(180);
      await api.answer('a');
      expect(f.results, <String>[], 'results');
      expect(f.loading, false, 'loading');
      expect(api.requests, ['a'], 'requests');
    }),
    'an error keeps the results, and the next success clears it': check((
      api,
      f,
    ) async {
      f.type('a');
      await wait(180);
      await api.answer('a');
      f.type('ab');
      await wait(180);
      await api.fail('ab');
      expect(f.error != null, true, 'has an error');
      expect(f.results, ['a 1', 'a 2'], 'results');
      expect(f.loading, false, 'loading');
      f.type('abc');
      await wait(180);
      await api.answer('abc');
      expect(f.error == null, true, 'error is cleared');
      expect(f.results, ['abc 1', 'abc 2'], 'results');
    }),
    'the error of an old search is not shown': check((api, f) async {
      f.type('a');
      await wait(180);
      f.type('ab');
      await wait(180);
      await api.answer('ab');
      await api.fail('a');
      expect(f.error == null, true, 'no error');
      expect(f.results, ['ab 1', 'ab 2'], 'results');
    }),
  };
}
