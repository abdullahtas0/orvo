// Snippets used in README.md and skills/ (see counter.dart).
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

// #region async_data
class User {
  const User(this.name);
  final String name;
}

class Api {
  Future<User> fetchUser(int id, {required CancelSignal cancel}) async =>
      User('user $id');
}

final api = state((ref) => Api(), name: 'api');
final userId = state((ref) => 1, name: 'userId');

final user = asyncDerived((ref) async {
  final id = ref.watch(userId);
  return ref.watch(api).fetchUser(id, cancel: ref.cancelSignal);
}, name: 'user');

class UserName extends OrvoWidget {
  const UserName({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return switch (ref.watch(user)) {
      AsyncData(:final value) => Text(value.name),
      AsyncError(:final error) => Text('Error: $error'),
      AsyncLoading(isRefreshing: true, :final valueOrNull) => Text(
        '${valueOrNull?.name} (refreshing)',
      ),
      AsyncLoading() || AsyncIdle() => const CircularProgressIndicator(),
    };
  }
}
// #endregion async_data
