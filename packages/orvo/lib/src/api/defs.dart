/// Node definitions: what a piece of state is, independent of where it
/// lives. Values live in an [OrvoContainer]; the same definition has one
/// node per container, created on first use (ADR-0005).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../core/graph.dart' show Equality;
import '../core/lifecycle.dart' show AppLifecycle;
import 'async_value.dart';
import 'container.dart';

/// A definition of a node of type [T].
sealed class NodeDef<T> {
  NodeDef._(this.name, this.equals, this.sensitive);

  /// Used in errors, diagnostics and DevTools.
  final String? name;

  /// Decides whether a new value is a change; defaults to `==`.
  final Equality<T>? equals;

  /// Whether observers must never see this node's value.
  final bool sensitive;

  /// The family and key this definition was made for, or null for a
  /// global definition (ADR-0021). Set by [Family.call].
  _Member? _member;

  /// The container that last resolved this definition, and the node it
  /// resolved it to: a one-entry cache that saves the container's map
  /// lookup on every read (ADR-0024). Checked against the container and the
  /// node's state on every use; a miss falls back to the map.
  @internal
  Object? cacheOwner;

  /// See [cacheOwner].
  @internal
  Object? cacheNode;

  /// Calls the [visitor] method for this kind of definition with the
  /// definition's own value type. The container uses it to create nodes of
  /// the right type, whatever type a call site inferred.
  @internal
  R accept<R>(DefVisitor<R> visitor);

  @override
  String toString() => name ?? '$runtimeType#${identityHashCode(this)}';
}

/// What `ref.invalidate` takes (ADR-0037): an async definition (usually a
/// `query`), one key of a family (`item(42)`), or a whole family (`item`).
/// A state or a derived value is not stale data, so passing one does not
/// compile.
sealed class Invalidatable {}

/// Dispatches on the kind of a [NodeDef] with its value type.
@internal
abstract interface class DefVisitor<R> {
  /// Visits a state definition.
  R visitState<X>(StateDef<X> def);

  /// Visits a derived definition.
  R visitDerived<X>(DerivedDef<X> def);

  /// Visits an async definition.
  R visitAsync<X>(AsyncDerivedDef<X> def);

  /// Visits the future of an async definition.
  R visitAsyncFuture<X>(AsyncFutureDef<X> def);

  /// Visits an action definition.
  R visitAction<A, X>(ActionDef<A, X> def);
}

/// A writable value. Its initial value is computed on first use.
final class StateDef<T> extends NodeDef<T> {
  StateDef._(
    this.initial,
    String? name,
    Equality<T>? equals,
    bool sensitive, [
    this.persist,
  ]) : super._(name, equals, sensitive);

  /// How a `persisted` state is restored and saved (ADR-0028), or null.
  @internal
  final Persist? persist;

  /// Computes the initial value. [Ref.watch] here is a one-time read: the
  /// value is not recomputed when what it read changes.
  final T Function(Ref ref) initial;

  /// Replaces the initial value in one container (tests, scopes).
  Override overrideWithValue(T value) =>
      Override._(this, (_) => value, hasValue: true, value: value);

  /// A write of [value] to this state, for [Ref.set]:
  ///
  /// ```dart
  /// ref.set(counter.to(5));
  /// ```
  ///
  /// [value] is checked against this state's type at compile time, so
  /// `counter.to(1.5)` on an `int` state does not compile, and
  /// `names.to(const [])` is a `List<String>` (ADR-0019).
  StateWrite<T> to(T value) => StateWrite._(this, value);

  @override
  R accept<R>(DefVisitor<R> visitor) => visitor.visitState<T>(this);
}

/// A write of [value] to [def], made by [StateDef.to] and applied with
/// [Ref.set].
final class StateWrite<T> {
  const StateWrite._(this.def, this.value);

  /// The state to write.
  final StateDef<T> def;

  /// The value to write.
  final T value;
}

/// A value computed from other nodes, recomputed only when something it
/// watched changes.
final class DerivedDef<T> extends NodeDef<T> {
  DerivedDef._(this.compute, String? name, Equality<T>? equals, bool sensitive)
    : super._(name, equals, sensitive);

  /// Computes the value; use [Ref.watch] to depend on other nodes.
  final T Function(Ref ref) compute;

  /// Replaces the computation in one container (tests, scopes).
  Override overrideWith(T Function(Ref ref) compute) =>
      Override._(this, compute);

  /// Replaces the value with a constant in one container.
  Override overrideWithValue(T value) =>
      Override._(this, (_) => value, hasValue: true, value: value);

  @override
  R accept<R>(DefVisitor<R> visitor) => visitor.visitDerived<T>(this);
}

/// A value produced by asynchronous work, exposed as an [AsyncValue].
///
/// The work runs when the node is first used and again when anything it
/// watched changes, or on `refresh`. Only the latest run's result is applied
/// (INV-22); earlier runs get their [AsyncRef.cancelSignal] triggered.
final class AsyncDerivedDef<T> extends NodeDef<AsyncValue<T>>
    implements Invalidatable {
  AsyncDerivedDef._(
    this.compute,
    String? name,
    bool sensitive, {
    this.queryOptions,
    this.paging,
    this.streamSource,
    this.pagedRequest,
    this.keepPrevious = true,
  }) : super._(name, null, sensitive);

  /// The retry and release settings of a `paged` definition (ADR-0050).
  @internal
  final PagedRequest? pagedRequest;

  /// Whether a run started by a change of what it watched keeps the
  /// previous data while it loads and after it fails (ADR-0049).
  @internal
  final bool keepPrevious;

  /// The stream of a definition made with `stream` (ADR-0042), or null.
  @internal
  final Stream<T> Function(AsyncRef ref)? streamSource;

  /// The query behavior of a definition made with `query` (ADR-0023), or
  /// null for a plain `asyncDerived`. Settings it leaves null come from the
  /// container's [QueryDefaults] (ADR-0044).
  @internal
  final QueryRequest? queryOptions;

  /// The paging behavior of a definition made with `paged` (ADR-0026), or
  /// null.
  @internal
  final Paging? paging;

  /// Does the work. [AsyncRef.watch] tracks dependencies before and after
  /// `await`, as long as this run is still the latest.
  final FutureOr<T> Function(AsyncRef ref) compute;

  /// Replaces the work in one container (tests, scopes).
  Override overrideWith(FutureOr<T> Function(AsyncRef ref) compute) =>
      Override._(this, (ref) => compute(ref as AsyncRef));

  /// Replaces the stream of a definition made with `stream` in one
  /// container (tests, scopes), for example with a `StreamController`'s.
  Override overrideWithStream(Stream<T> Function(AsyncRef ref) subscribe) {
    if (streamSource == null) {
      throw ArgumentError.value(
        this,
        'this',
        'overrideWithStream is for definitions made with stream()',
      );
    }
    return Override._(this, (ref) => subscribe(ref as AsyncRef));
  }

  /// The result of the current loading period as a [Future], to await
  /// this node from other asynchronous work or from a callback (ADR-0020):
  ///
  /// ```dart
  /// final stories = asyncDerived((ref) async {
  ///   final ids = await ref.watch(storyIds.future);
  ///   return api.fetchStories(ids.take(20));
  /// });
  /// ```
  ///
  /// Watching it re-runs the watcher when this node starts loading again.
  /// The future completes with the first data or error after loading
  /// started, even if runs in between were superseded (INV-32). Reading it
  /// does not start a second run.
  late final AsyncFutureDef<T> future = AsyncFutureDef<T>._(this);

  @override
  R accept<R>(DefVisitor<R> visitor) => visitor.visitAsync<T>(this);
}

/// The result of an [AsyncDerivedDef] as a [Future]; see
/// [AsyncDerivedDef.future].
final class AsyncFutureDef<T> extends NodeDef<Future<T>> {
  AsyncFutureDef._(this.source)
    : super._(
        source.name == null ? null : '${source.name}.future',
        null,
        source.sensitive,
      );

  /// The asynchronous definition whose result this is.
  final AsyncDerivedDef<T> source;

  // The future of a keyed definition is keyed too: created lazily, after
  // Family.call has set the source's member.
  @override
  _Member? get _member => source._member;

  @override
  set _member(_Member? value) {}

  @override
  R accept<R>(DefVisitor<R> visitor) => visitor.visitAsyncFuture<T>(this);
}

/// The [Ref] given to asynchronous work.
abstract interface class AsyncRef implements Ref {
  /// Triggered when this run is superseded or the container is disposed.
  CancelSignal get cancelSignal;

  /// Whether this run is still the latest; results of other runs are
  /// ignored.
  bool get isCurrent;
}

/// How an action behaves when it is run while a previous run is still in
/// progress (ADR-0010).
sealed class Concurrency {
  const Concurrency._();

  /// Every call runs. The state shows the latest started run.
  static const Concurrency concurrent = _Concurrent();

  /// A call made while a run is in progress is ignored.
  static const Concurrency drop = _Drop();

  /// A new call supersedes the running one: the old run's cancel signal is
  /// triggered and its result is ignored.
  static const Concurrency restart = _Restart();

  /// Calls run one after another, in order.
  static const Concurrency queue = _Queue();

  /// Only the last call within a quiet period of [duration] runs.
  const factory Concurrency.debounce(Duration duration) = Debounce;
}

final class _Concurrent extends Concurrency {
  const _Concurrent() : super._();

  @override
  String toString() => 'concurrent';
}

final class _Drop extends Concurrency {
  const _Drop() : super._();

  @override
  String toString() => 'drop';
}

final class _Restart extends Concurrency {
  const _Restart() : super._();

  @override
  String toString() => 'restart';
}

final class _Queue extends Concurrency {
  const _Queue() : super._();

  @override
  String toString() => 'queue';
}

/// The [Concurrency.debounce] policy.
final class Debounce extends Concurrency {
  /// Creates a debounce policy.
  const Debounce(this.duration) : super._();

  /// The quiet period.
  final Duration duration;

  @override
  String toString() => 'debounce($duration)';
}

/// The [Ref] given to an action run.
abstract interface class ActionRef implements Ref {
  /// Triggered when this run is superseded (restart), debounced away, or
  /// the container is disposed.
  CancelSignal get cancelSignal;

  /// Whether this run's result will be applied to the action's state.
  bool get isCurrent;
}

/// Something to do on demand, for example saving a form. Watching an action
/// gives its latest outcome as an [AsyncValue]: idle until first run, then
/// loading, data or error.
final class ActionDef<A, T> extends NodeDef<AsyncValue<T>> {
  ActionDef._(
    this.body,
    this.concurrency,
    String? name,
    bool sensitive, [
    this.concurrencyKey,
  ]) : super._(name, null, sensitive);

  /// The work, given the argument passed to `run`.
  final FutureOr<T> Function(ActionRef ref, A argument) body;

  /// What happens when it is run while a run is in progress.
  final Concurrency concurrency;

  /// What calls must have in common to affect each other through
  /// [concurrency]; null if every call does.
  final Object? Function(A argument)? concurrencyKey;

  /// Replaces the work in one container (tests, scopes).
  Override overrideWith(FutureOr<T> Function(ActionRef ref, A argument) body) =>
      Override._(this, (_) => body);

  @override
  R accept<R>(DefVisitor<R> visitor) => visitor.visitAction<A, T>(this);
}

/// Replaces a definition's initial value or computation in one container.
final class Override {
  Override._(
    NodeDef<Object?> this.def,
    Object? Function(Ref ref) this.create, {
    this.hasValue = false,
    this.value,
  }) : family = null,
       familyReplacement = null;

  Override._family(
    Family<Object?, NodeDef<Object?>> this.family,
    Family<Object?, NodeDef<Object?>> this.familyReplacement,
  ) : def = null,
      create = null,
      hasValue = false,
      value = null;

  /// The definition being replaced, for a definition override.
  @internal
  final NodeDef<Object?>? def;

  /// Creates the replacement value, for a definition override.
  @internal
  final Object? Function(Ref ref)? create;

  /// Whether this override gives a constant value ([value]), which a
  /// scope compares when it rebuilds (ADR-0031).
  @internal
  final bool hasValue;

  /// The value of an `overrideWithValue`.
  @internal
  final Object? value;

  /// The family being replaced, for a family override.
  @internal
  final Family<Object?, NodeDef<Object?>>? family;

  /// Builds the replacement definitions, for a family override.
  @internal
  final Family<Object?, NodeDef<Object?>>? familyReplacement;
}

/// Defines a writable value.
///
/// ```dart
/// final counter = state((ref) => 0, name: 'counter');
/// ```
StateDef<T> state<T>(
  T Function(Ref ref) initial, {
  String? name,
  Equality<T>? equals,
  bool sensitive = false,
}) => StateDef<T>._(initial, name, equals, sensitive);

/// Defines a value computed from other nodes.
///
/// ```dart
/// final doubled = derived((ref) => ref.watch(counter) * 2);
/// ```
DerivedDef<T> derived<T>(
  T Function(Ref ref) compute, {
  String? name,
  Equality<T>? equals,
  bool sensitive = false,
}) => DerivedDef<T>._(compute, name, equals, sensitive);

/// Defines a value produced by asynchronous work.
///
/// The work starts the first time the value is read or watched, not when
/// the definition is created. Until it finishes, the value is
/// [AsyncLoading].
///
/// ```dart
/// final user = asyncDerived((ref) async {
///   final id = ref.watch(userId);
///   return api.fetchUser(id, cancel: ref.cancelSignal);
/// });
/// ```
AsyncDerivedDef<T> asyncDerived<T>(
  FutureOr<T> Function(AsyncRef ref) compute, {
  String? name,
  bool sensitive = false,
  bool keepPrevious = true,
}) =>
    AsyncDerivedDef<T>._(compute, name, sensitive, keepPrevious: keepPrevious);

/// Defines an action.
///
/// ```dart
/// final save = action(
///   (ref, Note note) => api.save(note, cancel: ref.cancelSignal),
///   concurrency: Concurrency.restart,
/// );
/// ```
///
/// [concurrency] applies to all calls together. With [concurrencyKey] it
/// applies per key (ADR-0053): two notes are saved at the same time, and
/// saving one note again replaces only its own save.
///
/// ```dart
/// final save = action(
///   (ref, Note note) => api.save(note, cancel: ref.cancelSignal),
///   concurrency: Concurrency.restart,
///   concurrencyKey: (Note note) => note.id,
/// );
/// ```
///
/// Write the type of its parameter. Keys must compare by value, like the keys
/// of a [family]. The action has one state for all keys: that of the run
/// started last.
ActionDef<A, T> action<A, T>(
  FutureOr<T> Function(ActionRef ref, A argument) body, {
  Concurrency concurrency = Concurrency.concurrent,
  Object? Function(A argument)? concurrencyKey,
  String? name,
  bool sensitive = false,
}) => ActionDef<A, T>._(body, concurrency, name, sensitive, concurrencyKey);

/// Watching one part of a value (ADR-0043).
extension NodeDefSelect<T> on NodeDef<T> {
  /// A derived value of [selector] applied to this definition's value: it
  /// changes, and its watchers rerun, only when the selected part changes
  /// by `==` (or [equals]).
  ///
  /// ```dart
  /// String? accountId(Me? m) => m?.id;
  ///
  /// final sessions = query((ref) async {
  ///   // Reloads when the account changes, not on every profile refresh.
  ///   final owner = ref.watch(me.select(accountId));
  ///   return api.sessions(owner, cancel: ref.cancelSignal);
  /// });
  /// ```
  ///
  /// A selection is keyed like a `family` member, by this definition and
  /// the selector function: nothing to declare, and released when nothing
  /// watches it. Pass a top-level or static function, or a tear-off. A
  /// function literal is a new function each time the code around it runs,
  /// so one written in a `derived`, a query or a widget's `build` makes a
  /// new selection, and runs the selector again, on every rerun. The result
  /// is still right; orvo_lint's `orvo_inline_select` points at it.
  DerivedDef<R> select<R>(
    R Function(T value) selector, {
    Equality<R>? equals,
  }) => _selections(_Selection<T, R>(this, selector, equals)) as DerivedDef<R>;
}

/// One `select` call's key: the source and the selector. Equal when the
/// source is the same definition (or the same key of a family) and the
/// selector is the same function.
final class _Selection<T, R> {
  _Selection(this.source, this.selector, this.equals)
    : _selector = selector,
      _equals = equals;

  final NodeDef<T> source;
  final R Function(T value) selector;
  final Equality<R>? equals;

  // The same functions as Object, to compare selections of other types
  // (reading `selector` through `_Selection<Object?, Object?>` would check
  // its type, and a function of `Me` is not one of `Object?`).
  final Object _selector;
  final Object? _equals;

  DerivedDef<R> build() => DerivedDef<R>._(
    (ref) => selector(ref.watch(source)),
    source.name == null ? null : '${source.name}.select',
    equals,
    source.sensitive,
  );

  bool _sameSource(NodeDef<Object?> other) {
    if (identical(source, other)) return true;
    final a = source._member, b = other._member;
    return a != null && a == b;
  }

  @override
  bool operator ==(Object other) =>
      other is _Selection &&
      identical(other._selector, _selector) &&
      identical(other._equals, _equals) &&
      _sameSource(other.source);

  @override
  int get hashCode => Object.hash(source._member ?? source, _selector);
}

/// The definitions `select` makes, one per selection.
final Family<_Selection<Object?, Object?>, DerivedDef<Object?>> _selections =
    family((_Selection<Object?, Object?> s) => s.build(), name: 'select');

/// Defines a value fed by a stream (ADR-0042): connectivity changes, a
/// server-sent event stream, push messages, an auth state stream.
///
/// ```dart
/// final connectivity = stream(
///   (ref) => Connectivity().onConnectivityChanged,
///   name: 'connectivity',
/// );
///
/// // In a widget:
/// final results = ref.watch(connectivity).valueOrNull;
/// ```
///
/// - Watching it gives an [AsyncValue]: loading until the first event,
///   then the latest event as [AsyncData]; an error event is an
///   [AsyncError] that keeps the last data, and later events replace it.
/// - It is subscribed while something watches it. When the last watcher
///   leaves, the subscription is cancelled and the last value is kept; the
///   next watcher subscribes again. A read that nobody watches subscribes
///   until the end of the current event.
/// - What [subscribe] watched before returning the stream is a dependency:
///   when it changes, the old subscription is cancelled and [subscribe]
///   runs again.
/// - `.future` completes with the first event after (re)subscribing.
/// - If the stream ends, the last value stays. A stream that ends without
///   any event is an error.
AsyncDerivedDef<T> stream<T>(
  Stream<T> Function(AsyncRef ref) subscribe, {
  String? name,
  bool sensitive = false,
}) => AsyncDerivedDef<T>._(
  (ref) => throw StateError('stream definitions are subscribed, not run'),
  name,
  sensitive,
  streamSource: subscribe,
);

/// Defines an action without an argument (ADR-0037): sign out, clear,
/// retry.
///
/// ```dart
/// final signOut = task((ref) async {
///   await api.signOut(cancel: ref.cancelSignal);
///   ref.set(session.to(null));
/// });
///
/// // In a widget:
/// onPressed: () => ref.trigger(signOut),
/// ```
///
/// It is an ordinary action whose argument is `null`: watch it for its
/// state; `ref.attemptTrigger(signOut)` tells how the call ended, and
/// `ref.run(signOut, null)` works too.
ActionDef<Null, T> task<T>(
  FutureOr<T> Function(ActionRef ref) body, {
  Concurrency concurrency = Concurrency.concurrent,
  String? name,
  bool sensitive = false,
}) => ActionDef<Null, T>._((ref, _) => body(ref), concurrency, name, sensitive);

/// The family and key of a keyed definition.
final class _Member {
  _Member(this.family, this.key);

  final Family<Object?, NodeDef<Object?>> family;
  final Object? key;

  @override
  bool operator ==(Object other) =>
      other is _Member && identical(other.family, family) && other.key == key;

  @override
  int get hashCode => Object.hash(identityHashCode(family), key);
}

/// The family and key of [def], or null for a global definition.
@internal
({Family<Object?, NodeDef<Object?>> family, Object? key})? memberOf(
  NodeDef<Object?> def,
) {
  final member = def._member;
  return member == null ? null : (family: member.family, key: member.key);
}

/// The definition [family] builds for [key] in a container with this
/// override, or the family's own definition.
@internal
NodeDef<Object?> buildMember(
  Family<Object?, NodeDef<Object?>> family,
  Object? key,
  Family<Object?, NodeDef<Object?>>? replacement,
) {
  final def = (replacement ?? family)._build(key);
  if (def is ActionDef) {
    throw ArgumentError(
      'family() cannot build an action: an action already takes an '
      'argument, so pass the key as the argument instead. If only calls '
      "with the same key may affect each other, give the action a "
      "'concurrencyKey'.",
    );
  }
  def._member = _Member(family, key);
  return def;
}

/// Definitions made from a key, one node per key in each container
/// (ADR-0021).
///
/// ```dart
/// final story = family(
///   (int id) => asyncDerived((ref) => api.fetchStory(id), name: 'story($id)'),
/// );
///
/// // In a widget:
/// final value = ref.watch(story(42));
/// ```
///
/// Keys must compare by value (`int`, `String`, enums, records, or classes
/// with `==`). A keyed node that nothing watches is released at the end of
/// the turn, and its asynchronous work is cancelled; reading the key again
/// builds it again. A key that is only read, not watched, is released the
/// same way. Global definitions are never released.
final class Family<K, D extends NodeDef<Object?>> implements Invalidatable {
  Family._(this._builder, this.name);

  final D Function(K key) _builder;

  /// Used in diagnostics.
  final String? name;

  NodeDef<Object?> _build(Object? key) => _builder(key as K);

  /// The definition for [key]. Equal keys share one node in a container.
  ///
  /// Recently used keys return the definition built before instead of
  /// running the builder again: a widget calls `story(id)` on every build,
  /// and building the definition cost as much as the rest of a watch
  /// (ADR-0024). Definitions are immutable, so this changes nothing else.
  D call(K key) {
    final recent = _recent[key];
    if (recent != null) return recent;
    final def =
        buildMember(this as Family<Object?, NodeDef<Object?>>, key, null) as D;
    // Bounded: cleared when full (removing the oldest one by one walks the
    // holes a LinkedHashMap leaves behind).
    if (_recent.length >= _recentLimit) _recent.clear();
    _recent[key] = def;
    return def;
  }

  /// How many definitions [call] keeps.
  static const int _recentLimit = 1024;
  final Map<K, D> _recent = {};

  /// Replaces the definition of every key in one container (tests,
  /// scopes). [build] must return the same kind of definition.
  Override overrideWith(D Function(K key) build) => Override._family(
    this as Family<Object?, NodeDef<Object?>>,
    Family<K, D>._(build, name) as Family<Object?, NodeDef<Object?>>,
  );

  @override
  String toString() => name ?? 'family#${identityHashCode(this)}';
}

/// The app lifecycle of the container (ADR-0012), normalized across
/// platforms. Watch it like any other definition:
///
/// ```dart
/// final polling = derived((ref) => ref.watch(appLifecycle).visible);
/// ```
///
/// For work that must run on a transition (saving when the app is hidden),
/// register a hook with `container.lifecycle.on` instead.
final DerivedDef<AppLifecycle> appLifecycle = derived(
  (ref) => ref.container.lifecycle.state.value,
  name: 'appLifecycle',
);

/// Defines a [Family]: one definition per key, built by [build].
Family<K, D> family<K, D extends NodeDef<Object?>>(
  D Function(K key) build, {
  String? name,
}) => Family<K, D>._(build, name);

/// How a failed `query` is retried (ADR-0023).
final class RetryPolicy {
  /// Retries up to [maxRetries] times, waiting [minDelay], then twice as long
  /// each time, up to [maxDelay]. [Error]s (programming errors) are not
  /// retried.
  const RetryPolicy.exponential({
    this.maxRetries = 3,
    this.minDelay = const Duration(milliseconds: 200),
    this.maxDelay = const Duration(milliseconds: 6400),
  }) : _delay = null;

  /// Retries as [delay] decides: the wait before retry number
  /// `retryCount + 1`, or null to stop.
  RetryPolicy(Duration? Function(int retryCount, Object error) delay)
    : _delay = delay,
      maxRetries = 0,
      minDelay = Duration.zero,
      maxDelay = Duration.zero;

  /// Never retries.
  static const RetryPolicy none = RetryPolicy.exponential(maxRetries: 0);

  /// Retries at most this many times ([RetryPolicy.exponential]).
  final int maxRetries;

  /// The first wait ([RetryPolicy.exponential]).
  final Duration minDelay;

  /// The longest wait ([RetryPolicy.exponential]).
  final Duration maxDelay;

  final Duration? Function(int retryCount, Object error)? _delay;

  /// The wait before retrying after [retryCount] retries failed with
  /// [error], or null to give up.
  Duration? delayFor(int retryCount, Object error) {
    final custom = _delay;
    if (custom != null) return custom(retryCount, error);
    if (retryCount >= maxRetries || error is Error) return null;
    final delay = minDelay * math.pow(2, retryCount).toInt();
    return delay > maxDelay ? maxDelay : delay;
  }
}

/// How a `paged` definition loads its next page (ADR-0026). The values are
/// `PagedList`s; typed by the implementation in `paged.dart`.
@internal
abstract interface class Paging {
  /// Whether [current] has a next page.
  bool hasMore(Object? current);

  /// Loads the page after [current]'s last one and returns the longer list.
  Future<Object?> loadMore(AsyncRef ref, Object? current);

  /// [current] while its next page loads.
  Object? loading(Object? current);

  /// [current] after loading its next page failed.
  Object? failed(Object? current, Object error, StackTrace stackTrace);

  /// [current] without a page load in progress.
  Object? idle(Object? current);
}

/// The retry and release settings of a `paged` definition (ADR-0050);
/// null means the container's default.
@internal
final class PagedRequest {
  const PagedRequest({this.retry, this.cacheTime, this.keepAlive = false});

  final RetryPolicy? retry;
  final Duration? cacheTime;
  final bool keepAlive;
}

/// An async definition with paging, for `paged` (ADR-0026).
@internal
AsyncDerivedDef<T> pagedDef<T>(
  FutureOr<T> Function(AsyncRef ref) firstPage,
  Paging paging, {
  String? name,
  bool sensitive = false,
  RetryPolicy? retry,
  Duration? cacheTime,
  bool keepAlive = false,
  bool keepPrevious = true,
}) => AsyncDerivedDef<T>._(
  firstPage,
  name,
  sensitive,
  paging: paging,
  pagedRequest: PagedRequest(
    retry: retry,
    cacheTime: cacheTime,
    keepAlive: keepAlive,
  ),
  keepPrevious: keepPrevious,
);

/// How a `persisted` state is restored and saved (ADR-0028). Typed by the
/// implementation in `persist.dart`.
@internal
abstract interface class Persist {
  /// The storage key.
  String get key;

  /// The state holding the store (`persistStore` or `restorationStore`).
  NodeDef<Object?> get store;

  /// Whether a missing store is an error (persisted: OV011) or means the
  /// value is not kept (restorable, where the platform has no
  /// restoration).
  bool get storeRequired;

  /// How long after a change it is saved.
  Duration get debounce;

  /// Whether writing the initial value removes the key instead (ADR-0040).
  bool get deleteWhenInitial;

  /// Combines the stored value with one written before an asynchronous
  /// store answered. Null: the written value wins. When set, nothing is
  /// saved until the store has answered (the offline queue, ADR-0030).
  Object? Function(Object? stored, Object? written)? get merge;

  /// Decodes stored text: reads the version header, migrates, decodes.
  /// Throws if it cannot.
  FutureOr<Object?> decode(String stored);

  /// Encodes [value] with the version header.
  FutureOr<String> encode(Object? value);

  /// Reports a failure to restore or save.
  void report(Object error, StackTrace stackTrace);
}

/// A state with persistence, for `persisted` (ADR-0028).
@internal
StateDef<T> persistedDef<T>(
  T Function(Ref ref) initial,
  Persist persist, {
  String? name,
  Equality<T>? equals,
  bool sensitive = false,
}) => StateDef<T>._(initial, name, equals, sensitive, persist);

/// What a container gives the queries that do not set their own
/// (ADR-0044): `OrvoScope(queryDefaults: ...)` or
/// `OrvoContainer(queryDefaults: ...)`.
///
/// ```dart
/// // This app refreshes its lists from a server-sent events line on every
/// // reconnect: the built-in triggers would load them a second time.
/// OrvoScope(
///   queryDefaults: const QueryDefaults(
///     refetchOnVisible: false,
///     refetchOnReconnect: false,
///   ),
///   child: const App(),
/// )
/// ```
final class QueryDefaults {
  /// Creates query defaults; each one is `query`'s own default unless given.
  const QueryDefaults({
    this.staleTime = Duration.zero,
    this.cacheTime = const Duration(minutes: 5),
    this.refetchOnVisible = true,
    this.refetchOnReconnect = true,
  });

  /// See `query(staleTime:)`.
  final Duration staleTime;

  /// See `query(cacheTime:)`.
  final Duration cacheTime;

  /// See `query(refetchOnVisible:)`.
  final bool refetchOnVisible;

  /// See `query(refetchOnReconnect:)`.
  final bool refetchOnReconnect;
}

/// What a `query` set itself; null means the container's default.
@internal
final class QueryRequest {
  const QueryRequest({
    required this.staleTime,
    required this.cacheTime,
    required this.retry,
    required this.refetchInterval,
    required this.refetchIntervalFor,
    required this.refetchOnVisible,
    required this.refetchOnReconnect,
    required this.keepAlive,
  });

  final Duration? staleTime;
  final Duration? cacheTime;
  final RetryPolicy? retry;
  final Duration? refetchInterval;

  /// See `query(refetchIntervalFor:)`; called with the query's data.
  final Duration? Function(Object? value)? refetchIntervalFor;
  final bool? refetchOnVisible;
  final bool? refetchOnReconnect;
  final bool keepAlive;

  /// The settings in a container with [defaults].
  QueryOptions resolve(QueryDefaults defaults) => QueryOptions(
    staleTime: staleTime ?? defaults.staleTime,
    cacheTime: cacheTime ?? defaults.cacheTime,
    retry: retry,
    refetchInterval: refetchInterval,
    refetchIntervalFor: refetchIntervalFor,
    refetchOnVisible: refetchOnVisible ?? defaults.refetchOnVisible,
    refetchOnReconnect: refetchOnReconnect ?? defaults.refetchOnReconnect,
    keepAlive: keepAlive,
  );
}

/// The settings of a `query` in a container.
@internal
final class QueryOptions {
  const QueryOptions({
    required this.staleTime,
    required this.cacheTime,
    required this.retry,
    required this.refetchInterval,
    required this.refetchIntervalFor,
    required this.refetchOnVisible,
    required this.refetchOnReconnect,
    this.keepAlive = false,
  });

  final Duration staleTime;
  final Duration cacheTime;

  /// Null: the container's policy (`OrvoContainer(retry:)`), else
  /// [RetryPolicy.exponential].
  final RetryPolicy? retry;
  final Duration? refetchInterval;

  /// See `query(refetchIntervalFor:)`; called with the query's data.
  final Duration? Function(Object? value)? refetchIntervalFor;
  final bool refetchOnVisible;
  final bool refetchOnReconnect;

  /// Never released for being unwatched (ADR-0041).
  final bool keepAlive;
}

/// Whether the app is online. Feed it from a connectivity plugin; queries
/// with `refetchOnReconnect` reload stale data when it turns true
/// (ADR-0023). orvo does not depend on a plugin, so it starts as true.
///
/// ```dart
/// connectivity.onConnectivityChanged.listen(
///   (results) => container.set(online.to(!results.contains(ConnectivityResult.none))),
/// );
/// ```
final StateDef<bool> online = state((ref) => true, name: 'online');

/// Defines data loaded from a server, with freshness, cache time, refetch
/// triggers, retry and invalidation (ADR-0023).
///
/// ```dart
/// final todos = query(
///   (ref) => api.todos(cancel: ref.cancelSignal),
///   staleTime: const Duration(minutes: 1),
/// );
/// ```
///
/// - Data older than [staleTime] is stale. Stale data stays on screen and is
///   reloaded in the background when the query is watched again, when the
///   app becomes visible ([refetchOnVisible]) and when [online] turns true
///   ([refetchOnReconnect]). Unwatched queries never load on a trigger.
/// - [refetchInterval] polls while the query is watched and the app is
///   visible.
/// - [refetchIntervalFor] chooses the interval from the data, and null stops
///   the polling, for example when a job is done (ADR-0051). It is asked
///   again each time the data changes; after a failed load, the data that
///   was kept decides. While there is no data, [refetchInterval] applies.
///   The other triggers still reload the query.
/// - A failed load is retried with [retry]; while retrying the value is
///   `AsyncLoading` with `lastError` and `retryCount`. Without [retry], the
///   container's policy applies (`OrvoContainer(retry:)`, for example
///   [RetryPolicy.none] in tests), and without that
///   [RetryPolicy.exponential].
/// - A query that nothing watches is kept for [cacheTime], then released:
///   its data goes, and the next read loads it again (ADR-0041). Keyed or
///   not. With [keepAlive], it is kept for the container's life.
/// - `ref.invalidate(query)` makes it stale and reloads it if it is watched.
///
/// - [staleTime], [cacheTime], [refetchOnVisible] and [refetchOnReconnect]
///   left out come from the container's [QueryDefaults]
///   (`OrvoScope(queryDefaults:)`); without those, they are zero, 5
///   minutes, true and true (ADR-0044).
/// - An app that refreshes data from a push or server-sent-events channel
///   should turn off [refetchOnVisible] and [refetchOnReconnect] for that
///   data, or for every query with [QueryDefaults]: otherwise the trigger
///   and the channel's refresh load it twice.
///
/// The result is an ordinary async definition: watch it, await `.future`,
/// refresh it, put it in a `family`, override it.
AsyncDerivedDef<T> query<T>(
  FutureOr<T> Function(AsyncRef ref) fetch, {
  String? name,
  bool sensitive = false,
  Duration? staleTime,
  Duration? cacheTime,
  RetryPolicy? retry,
  Duration? refetchInterval,
  Duration? Function(T value)? refetchIntervalFor,
  bool? refetchOnVisible,
  bool? refetchOnReconnect,
  bool keepAlive = false,
  bool keepPrevious = true,
}) => AsyncDerivedDef<T>._(
  fetch,
  name,
  sensitive,
  keepPrevious: keepPrevious,
  queryOptions: QueryRequest(
    staleTime: staleTime,
    cacheTime: cacheTime,
    retry: retry,
    refetchInterval: refetchInterval,
    refetchIntervalFor: refetchIntervalFor == null
        ? null
        : (value) => refetchIntervalFor(value as T),
    refetchOnVisible: refetchOnVisible,
    refetchOnReconnect: refetchOnReconnect,
    keepAlive: keepAlive,
  ),
);
