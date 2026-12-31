// Snippets used in doc/guide/ and docs/migration.md for patterns of a whole
// app: stateful screens, listening, start-up work, releasing resources,
// actions without an argument, attempt and reset (see counter.dart).
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/persist.dart';
import 'package:orvo/query.dart';

// Stand-ins for an app's API.
class Session {
  const Session(this.userId);
  final String userId;
}

class AuthApi {
  Future<Session> signIn(String email, {required CancelSignal cancel}) async =>
      Session(email);
  Future<void> signOut({required CancelSignal cancel}) async {}
  Future<void> cancelBooking(String id, {required CancelSignal cancel}) async {}
}

final authApi = state((ref) => AuthApi(), name: 'authApi');
final session = state<Session?>((ref) => null, name: 'session');

final signIn = action(
  (ref, String email) async {
    final s = await ref.read(authApi).signIn(email, cancel: ref.cancelSignal);
    ref.set(session.to(s));
  },
  concurrency: Concurrency.drop,
  name: 'signIn',
);

// #region guide_task
final signOut = task(
  (ref) async {
    await ref.read(authApi).signOut(cancel: ref.cancelSignal);
    ref.set(session.to(null));
  },
  concurrency: Concurrency.drop, // a second tap is ignored
  name: 'signOut',
);

class SignOutButton extends OrvoWidget {
  const SignOutButton({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => TextButton(
    onPressed: () => ref.trigger(signOut),
    child: const Text('Sign out'),
  );
}
// #endregion guide_task

final cancelBooking = action(
  (ref, String id) =>
      ref.read(authApi).cancelBooking(id, cancel: ref.cancelSignal),
  concurrency: Concurrency.drop,
  name: 'cancelBooking',
);

// #region guide_attempt
Future<void> onCancelPressed(BuildContext context, Ref ref, String id) async {
  final messenger = ScaffoldMessenger.of(context);
  switch (await ref.attempt(cancelBooking, id)) {
    case ActionDone():
      messenger.showSnackBar(const SnackBar(content: Text('Cancelled')));
    case ActionFailed(:final error):
      messenger.showSnackBar(SnackBar(content: Text('Failed: $error')));
    case ActionSkipped():
      break; // a dropped double tap: nothing to say
  }
}
// #endregion guide_attempt

final saveNotifications = action(
  (ActionRef ref, bool on) async => on,
  concurrency: Concurrency.drop,
);

// #region guide_attempt_optimistic
class NotificationsSwitch extends OrvoStatefulWidget {
  const NotificationsSwitch({super.key});

  @override
  OrvoState<NotificationsSwitch> createState() => _NotificationsSwitchState();
}

class _NotificationsSwitchState extends OrvoState<NotificationsSwitch> {
  bool on = false;

  Future<void> toggle(bool next) async {
    final previous = on;
    setState(() => on = next); // optimistic: the switch moves at once
    switch (await ref.attempt(saveNotifications, next)) {
      case ActionDone():
        break;
      // A skipped call did not save either: roll back as on a failure.
      case ActionFailed() || ActionSkipped():
        if (mounted) setState(() => on = previous);
    }
  }

  @override
  Widget build(BuildContext context) => Switch(value: on, onChanged: toggle);
}
// #endregion guide_attempt_optimistic

// #region guide_reset
class BookingScreen extends OrvoStatefulWidget {
  const BookingScreen({required this.id, super.key});

  final String id;

  @override
  OrvoState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends OrvoState<BookingScreen> {
  @override
  void initState() {
    super.initState();
    // The outcome shown is this visit's, not the last booking's.
    ref.reset(cancelBooking);
  }

  @override
  Widget build(BuildContext context) {
    final cancel = ref.watch(cancelBooking);
    return Column(
      children: [
        if (cancel is AsyncData) const Text('Cancelled'),
        ElevatedButton(
          onPressed: cancel.isLoading
              ? null
              : () => ref.run(cancelBooking, widget.id),
          child: const Text('Cancel booking'),
        ),
      ],
    );
  }
}
// #endregion guide_reset

// #region guide_action_ref
/// A helper used by several actions: typed ActionRef, so it can pass the
/// run's cancel signal on.
Future<Session> refreshSession(ActionRef ref) =>
    ref.read(authApi).signIn('again', cancel: ref.cancelSignal);
// #endregion guide_action_ref

// #region guide_stateful
class SignInScreen extends OrvoStatefulWidget {
  const SignInScreen({super.key});

  @override
  OrvoState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends OrvoState<SignInScreen> {
  final email = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Stops by itself when the screen is disposed.
    ref.listen(session, (previous, next) {
      if (previous == null && next != null) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(signIn).isLoading;
    return Column(
      children: [
        TextField(controller: email, enabled: !busy),
        ElevatedButton(
          onPressed: busy ? null : () => ref.run(signIn, email.text),
          child: const Text('Sign in'),
        ),
      ],
    );
  }
}
// #endregion guide_stateful

// #region guide_listen_build
class SignInErrors extends OrvoWidget {
  const SignInErrors({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, Ref ref) {
    // One subscription while the widget keeps making this call; the
    // latest callback runs.
    ref.listen(signIn, (previous, next) {
      if (next case AsyncError(:final error)) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    });
    return child;
  }
}
// #endregion guide_listen_build

class PushService {
  PushService(this.auth);
  final AuthApi auth;
  final StreamController<String> messages = StreamController.broadcast();
  void dispose() => unawaited(messages.close());
}

// #region guide_on_dispose
final pushService = derived((ref) {
  final service = PushService(ref.watch(authApi));
  // Before the next computation, and when the container goes.
  ref.onDispose(service.dispose);
  return service;
}, name: 'pushService');
// #endregion guide_on_dispose

final restoreSession = task((ref) async {
  // Read a saved token, refresh it, ...
}, name: 'restoreSession');

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox();
}

// #region guide_on_create
void main() {
  runApp(
    OrvoScope(
      name: 'app',
      onCreate: (container) => container.trigger(restoreSession),
      child: const App(),
    ),
  );
}
// #endregion guide_on_create

class Booking {
  const Booking(this.id);
  final String id;
}

final bookings = state<AsyncValue<List<Booking>>>(
  (ref) => const AsyncLoading(),
  name: 'bookings',
);

class BookingList extends StatelessWidget {
  const BookingList(this.items, {super.key});
  final List<Booking> items;

  @override
  Widget build(BuildContext context) => Text('${items.length}');
}

// #region guide_has_value
class Bookings extends OrvoWidget {
  const Bookings({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => switch (ref.watch(bookings)) {
    // First, so that a failed reload (pull to refresh, a refetch when the
    // app comes back) shows its error too: `hasValue: true` also matches an
    // error that kept data. Put it after the next arm to keep the old list
    // on screen instead.
    AsyncError(:final error) => Text('Error: $error'),
    // Data, and a reload that kept data: no spinner while the list
    // refetches.
    AsyncValue(hasValue: true, :final requireValue) => BookingList(
      requireValue,
    ),
    _ => const CircularProgressIndicator(),
  };
}
// #endregion guide_has_value

// #region guide_refetch
Widget gallery(AsyncValue<List<String>> photos) => switch (photos) {
  // Same filter, reloading: keep the grid.
  AsyncLoading(refetch: true, :final previous?) => Text(
    '${previous.value.length} photos',
  ),
  // A new filter: the old photos belong to another one.
  AsyncLoading() => const CircularProgressIndicator(),
  AsyncData(:final value) => Text('${value.length} photos'),
  AsyncError(:final error) => Text('$error'),
  AsyncIdle() => const SizedBox(),
};
// #endregion guide_refetch

class MailApi {
  Future<List<String>> inbox(String account) async => const [];
}

final mailApi = state((ref) => MailApi(), name: 'mailApi');
final account = state((ref) => 'me@example.com', name: 'account');

// #region guide_keep_previous
final inbox = query(
  (ref) => ref.watch(mailApi).inbox(ref.watch(account)),
  // Another account's mail must never show, not even while the next
  // account loads or after its load fails. A refresh still keeps the list.
  keepPrevious: false,
  name: 'inbox',
);
// #endregion guide_keep_previous

class Dio {
  Dio(this.onUnauthorized);
  final Future<void> Function() onUnauthorized;
}

// #region guide_typed_cycle
// dio's interceptor runs an action that reads dio again: Dart cannot infer
// a type through the cycle (top_level_cycle). Write the type.
final DerivedDef<Dio> dio = derived(
  (ref) => Dio(() => ref.container.trigger(expireSession)),
  name: 'dio',
);

final expireSession = task((ref) async {
  ref.read(dio); // for example to clear its cache
  ref.set(session.to(null));
}, name: 'expireSession');
// #endregion guide_typed_cycle

class SecureStore implements PersistStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async => _values[key] = value;
}

final locale = persisted<String>(
  (ref) => 'en',
  key: 'locale',
  codec: PersistCodec(encode: (v) => v, decode: (s) => s),
);
final appLocked = persisted<bool>(
  (ref) => true,
  key: 'appLocked',
  codec: PersistCodec(encode: (v) => '$v', decode: (s) => s == 'true'),
);

// #region guide_preload
Future<void> startApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Read once, before the first frame: secure storage answers later.
  final store = await PreloadedPersistStore.load(
    SecureStore(),
    states: [locale, appLocked],
  );
  runApp(
    OrvoScope(
      overrides: [persistStore.overrideWithValue(store)],
      child: const App(),
    ),
  );
}
// #endregion guide_preload

// #region guide_delete_when_initial
final pendingCheckId = persisted<String?>(
  (ref) => null,
  key: 'check.id',
  codec: PersistCodec(encode: (v) => v!, decode: (s) => s),
  // Back to null removes the key, from a store that can delete.
  deleteWhenInitial: true,
);
// #endregion guide_delete_when_initial

class PaymentsApi {
  Future<Uri?> start(int cents, {required CancelSignal cancel}) async => null;
  Future<bool> finish({required CancelSignal cancel}) async => true;
}

final paymentsApi = state((ref) => PaymentsApi(), name: 'paymentsApi');

Future<bool> showSecureView(BuildContext context, Uri uri) async => true;

// #region guide_action_ui
typedef Payment = ({int cents, Future<bool> Function(Uri) confirm});

final payWithCheck = action((ref, Payment p) async {
  final api = ref.read(paymentsApi);
  final challenge = await api.start(p.cents, cancel: ref.cancelSignal);
  // The widget supplies the UI step; the action stays free of BuildContext.
  if (challenge != null && !await p.confirm(challenge)) return false;
  return api.finish(cancel: ref.cancelSignal);
}, concurrency: Concurrency.drop);

void onPayPressed(BuildContext context, Ref ref) => ref.run(payWithCheck, (
  cents: 4990,
  confirm: (Uri uri) => showSecureView(context, uri),
));
// #endregion guide_action_ui

enum Link { wifi, mobile, none }

/// Stand-in for connectivity_plus.
class Connectivity {
  Stream<List<Link>> get onConnectivityChanged => const Stream.empty();
}

// #region guide_stream
final connectivity = stream(
  (ref) => Connectivity().onConnectivityChanged,
  name: 'connectivity',
);

final isOffline = derived(
  (ref) => ref.watch(connectivity).valueOrNull?.contains(Link.none) ?? false,
  name: 'isOffline',
);
// #endregion guide_stream

class Me {
  const Me(this.id, this.name, this.locale);
  final String id;
  final String name;
  final String locale;
}

class SessionsApi {
  Future<List<String>> sessions(
    String? owner, {
    required CancelSignal cancel,
  }) async => [];
}

final me = state<Me?>((ref) => null, name: 'me');
final sessionsApi = state((ref) => SessionsApi(), name: 'sessionsApi');

// #region guide_select
// A top-level function: the same selection on every run.
String? accountId(Me? m) => m?.id;

final sessions = asyncDerived((ref) async {
  // Reloads when the account changes, not on every profile refresh.
  final owner = ref.watch(me.select(accountId));
  return ref.read(sessionsApi).sessions(owner, cancel: ref.cancelSignal);
}, name: 'sessions');
// #endregion guide_select

// #region guide_query_defaults
// Lists are refreshed from a server-sent events line on every reconnect:
// the built-in triggers would load them a second time.
void runLiveApp() => runApp(
  const OrvoScope(
    queryDefaults: QueryDefaults(
      refetchOnVisible: false,
      refetchOnReconnect: false,
    ),
    child: App(),
  ),
);
// #endregion guide_query_defaults

final liveBookings = query((ref) async => <String>[], name: 'bookings');

// #region guide_restart_loading
// Called when the live line (re)connects: a load already in flight started
// after the line went down, so it is the reload.
void onLiveLineConnected(Ref ref) =>
    ref.invalidate(liveBookings, restartLoading: false);
// #endregion guide_restart_loading

// #region guide_why_reload
/// Prints why each async value or query ran: its first load, a dependency
/// that changed, or `refresh(name)` (a refresh, an invalidate, a refetch
/// trigger, polling or a retry).
final class WhyReload implements GraphObserver {
  @override
  void onEvent(GraphEvent event) {
    if (event case EffectRan(:final node?, :final cause)
        when node.label.startsWith('async(')) {
      final by = cause.changedDependency?.label ?? 'its first load';
      debugPrint('${node.label} ran because of $by');
    }
  }
}

// OrvoScope(observer: WhyReload(), child: const App())
// #endregion guide_why_reload
