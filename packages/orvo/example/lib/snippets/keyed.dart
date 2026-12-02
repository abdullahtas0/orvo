// Snippets used in README.md and skills/ (see counter.dart).
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

// #region keyed
class Story {
  const Story(this.title);
  final String title;
}

class StoriesApi {
  Future<Story> fetch(int id, {required CancelSignal cancel}) async =>
      Story('story $id');
}

final storiesApi = state((ref) => StoriesApi(), name: 'storiesApi');

final story = family(
  (int id) => asyncDerived(
    (ref) => ref.watch(storiesApi).fetch(id, cancel: ref.cancelSignal),
    name: 'story($id)',
  ),
);

class StoryTitle extends OrvoWidget {
  const StoryTitle(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context, Ref ref) =>
      Text(ref.watch(story(id)).valueOrNull?.title ?? '…');
}
// #endregion keyed
