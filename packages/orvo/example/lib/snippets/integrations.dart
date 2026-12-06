// Snippets used in README.md and doc/guide/08-recipes.md (see counter.dart):
// GoRouter, Dio and package:http with orvo.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';

class User {
  const User(this.name);
  final String name;
}

// #region router_auth
/// The signed-in user, or null.
final session = state<User?>((ref) => null, name: 'session');
final isSignedIn = derived((ref) => ref.watch(session) != null);

/// Data that belongs to the signed-in user.
final inbox = query((ref) async {
  final user = ref.watch(session);
  return user == null ? <String>[] : ['Welcome, ${user.name}'];
}, name: 'inbox');

final signOut = action((ref, Object? _) {
  ref.set(session.to(null));
  // Queries that read `session` reload by themselves; anything cached
  // for the old user that does not read it is dropped here.
  ref.invalidate(inbox);
});

GoRouter appRouter(OrvoContainer container) => GoRouter(
  // GoRouter re-runs redirect when this notifies: sign in and sign out
  // move the user at once, from anywhere in the app.
  refreshListenable: container.listenable(isSignedIn),
  redirect: (context, state) {
    final signedIn = container.read(isSignedIn);
    final atSignIn = state.matchedLocation == '/sign-in';
    if (!signedIn) return atSignIn ? null : '/sign-in';
    return atSignIn ? '/' : null;
  },
  routes: [
    GoRoute(path: '/', builder: (context, state) => const InboxPage()),
    GoRoute(path: '/sign-in', builder: (context, state) => const SignInPage()),
  ],
);

class RouterApp extends StatefulWidget {
  const RouterApp({super.key});

  @override
  State<RouterApp> createState() => _RouterAppState();
}

class _RouterAppState extends State<RouterApp> {
  GoRouter? _router;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _router ??= appRouter(OrvoScope.containerOf(context));
  }

  @override
  void dispose() {
    _router?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MaterialApp.router(routerConfig: _router);
}
// #endregion router_auth

class InboxPage extends OrvoWidget {
  const InboxPage({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => Scaffold(
    body: Column(
      children: [
        for (final line in ref.watch(inbox).valueOrNull ?? const <String>[])
          Text(line),
        TextButton(
          onPressed: () => ref.run(signOut, null),
          child: const Text('Sign out'),
        ),
      ],
    ),
  );
}

class SignInPage extends OrvoWidget {
  const SignInPage({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => Scaffold(
    body: TextButton(
      onPressed: () => ref.set(session.to(const User('ada'))),
      child: const Text('Sign in'),
    ),
  );
}

final dio = state((ref) => Dio(), name: 'dio');
final httpClient = state((ref) => http.Client(), name: 'httpClient');

// #region cancel_dio
/// A Dio token that [signal] cancels. One expression, so it also fits
/// inside a callback: `cancelToken: cancelTokenFor(ref.cancelSignal)`.
CancelToken cancelTokenFor(CancelSignal signal) {
  final token = CancelToken();
  signal.onCancel(token.cancel);
  return token;
}

final userById = family(
  (int id) => query((ref) async {
    final response = await ref
        .watch(dio)
        .get<Map<String, Object?>>(
          '/users/$id',
          cancelToken: cancelTokenFor(ref.cancelSignal),
        );
    return User(response.data!['name']! as String);
  }),
);
// #endregion cancel_dio

// #region cancel_http
final userByIdHttp = family(
  (int id) => query((ref) async {
    // package:http aborts the request when the signal fires.
    final request = http.AbortableRequest(
      'GET',
      Uri.parse('https://example.com/users/$id'),
      abortTrigger: ref.cancelSignal.whenCancelled,
    );
    final response = await http.Response.fromStream(
      await ref.watch(httpClient).send(request),
    );
    final json = jsonDecode(response.body) as Map<String, Object?>;
    return User(json['name']! as String);
  }),
);
// #endregion cancel_http
