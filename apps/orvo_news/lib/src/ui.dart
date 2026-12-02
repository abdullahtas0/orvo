import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

import 'model.dart';
import 'state.dart';

/// The app. Expects an [OrvoScope] above it.
class NewsApp extends StatefulWidget {
  const NewsApp({super.key});

  @override
  State<NewsApp> createState() => _NewsAppState();
}

class _NewsAppState extends State<NewsApp> {
  void Function()? _unbind;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unbind ??= bindAppServices(OrvoScope.containerOf(context));
  }

  @override
  void dispose() {
    _unbind?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OrvoBuilder(
    builder: (context, ref) => MaterialApp(
      title: 'orvo news',
      themeMode: ref.watch(themeMode),
      theme: ThemeData(colorSchemeSeed: Colors.deepOrange),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.deepOrange,
        brightness: Brightness.dark,
      ),
      home: const HomePage(),
    ),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('orvo news'),
        actions: const [RefreshButton(), ThemeButton()],
      ),
      body: IndexedStack(
        index: _tab,
        children: const [FeedPage(), SearchPage(), SavedPage()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            key: Key('nav-feed'),
            icon: Icon(Icons.list),
            label: 'Feed',
          ),
          NavigationDestination(
            key: Key('nav-search'),
            icon: Icon(Icons.search),
            label: 'Search',
          ),
          NavigationDestination(
            key: Key('nav-saved'),
            icon: Icon(Icons.bookmark),
            label: 'Saved',
          ),
        ],
      ),
    );
  }
}

/// Reloads the feed. Pull to refresh needs touch: with a mouse (desktop,
/// web) Flutter does not drag scroll views by default.
class RefreshButton extends OrvoWidget {
  const RefreshButton({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final loading = ref.watch(feedStories).isLoading;
    return IconButton(
      key: const Key('refresh'),
      tooltip: 'Refresh',
      icon: const Icon(Icons.refresh),
      onPressed: loading ? null : () => refreshFeed(ref),
    );
  }
}

class ThemeButton extends OrvoWidget {
  const ThemeButton({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final mode = ref.watch(themeMode);
    final next = ThemeMode.values[(mode.index + 1) % ThemeMode.values.length];
    return IconButton(
      key: const Key('theme'),
      tooltip: 'Theme: ${mode.name}',
      icon: Icon(switch (mode) {
        ThemeMode.system => Icons.brightness_auto,
        ThemeMode.light => Icons.light_mode,
        ThemeMode.dark => Icons.dark_mode,
      }),
      onPressed: () => ref.set(themeMode.to(next)),
    );
  }
}

// --- Feed ------------------------------------------------------------------

class FeedPage extends StatelessWidget {
  const FeedPage({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    children: [
      FeedChips(),
      Expanded(child: FeedList()),
    ],
  );
}

class FeedChips extends OrvoWidget {
  const FeedChips({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final selected = ref.watch(selectedFeed);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          for (final feed in Feed.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: Key('feed-${feed.name}'),
                label: Text(feed.label),
                selected: feed == selected,
                onSelected: (_) => selectFeed(ref, feed),
              ),
            ),
        ],
      ),
    );
  }
}

class FeedList extends OrvoWidget {
  const FeedList({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final value = ref.watch(feedStories);
    final list = value.valueOrNull;
    if (list == null) {
      return switch (value) {
        AsyncError(:final error) => ErrorView(
          message: '$error',
          onRetry: () => refreshFeed(ref),
        ),
        _ => const Center(
          child: CircularProgressIndicator(key: Key('feed-loading')),
        ),
      };
    }
    final ids = list.items;
    return RefreshIndicator(
      onRefresh: () async {
        refreshFeed(ref);
        // Errors are shown in the list; the indicator only needs the end.
        await ref.read(feedStories.future).then<void>((_) {}, onError: (_) {});
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 600) loadMore(ref);
          return false;
        },
        child: ListView.builder(
          key: const Key('feed-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: ids.length + 1,
          itemBuilder: (context, i) {
            if (i < ids.length) return FeedRow(ids[i], rank: i + 1);
            return FeedFooter(
              loading: list.isLoadingMore,
              error: list.loadMoreError?.toString(),
              more: list.hasMore,
              onRetry: () => loadMore(ref),
            );
          },
        ),
      ),
    );
  }
}

/// One story of the feed, by id: watches its [item], loaded with its page.
class FeedRow extends OrvoWidget {
  const FeedRow(this.id, {required this.rank, super.key});

  final int id;
  final int rank;

  @override
  Widget build(BuildContext context, Ref ref) {
    final story = ref.watch(item(id)).valueOrNull;
    if (story == null) return const SizedBox(height: 72);
    return StoryTile(story, rank: rank);
  }
}

class FeedFooter extends StatelessWidget {
  const FeedFooter({
    required this.loading,
    required this.more,
    required this.onRetry,
    this.error,
    super.key,
  });

  final bool loading;
  final bool more;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (loading) {
      child = const CircularProgressIndicator(key: Key('feed-more-loading'));
    } else if (error != null) {
      child = TextButton(
        key: const Key('feed-more-retry'),
        onPressed: onRetry,
        child: Text('Could not load more: $error. Retry'),
      );
    } else if (!more) {
      child = const Text('End of feed', key: Key('feed-end'));
    } else {
      child = const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(child: child),
    );
  }
}

class StoryTile extends OrvoWidget {
  const StoryTile(this.story, {this.rank, super.key});

  final Item story;
  final int? rank;

  /// Build count, for the rebuild measurement in test/widget_test.dart.
  @visibleForTesting
  static int builds = 0;

  @override
  Widget build(BuildContext context, Ref ref) {
    builds++;
    final read = ref.watch(isRead(story.id));
    final saved = ref.watch(isBookmarked(story.id));
    final theme = Theme.of(context);
    final now = ref.container.clock();
    return ListTile(
      key: Key('story-${story.id}'),
      leading: rank == null
          ? null
          : Text('$rank', style: theme.textTheme.labelLarge),
      title: Text(
        story.title ?? '(untitled)',
        style: read ? TextStyle(color: theme.disabledColor) : null,
      ),
      subtitle: Text(
        [
          '${story.score} points',
          if (story.by != null) 'by ${story.by}',
          ago(story.time, now),
          '${story.descendants} comments',
          ?story.host,
        ].join(' · '),
      ),
      trailing: IconButton(
        key: Key('bookmark-${story.id}'),
        tooltip: saved ? 'Remove bookmark' : 'Bookmark',
        icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border),
        onPressed: () => toggleBookmark(ref, story),
      ),
      onTap: () => openStory(context, ref, story.id),
    );
  }
}

/// Opens the story page for [id].
void openStory(BuildContext context, Ref ref, int id) {
  markRead(ref, id);
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => StoryPage(id)));
}

class ErrorView extends StatelessWidget {
  const ErrorView({required this.message, required this.onRetry, super.key});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, key: const Key('error'), textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('retry'),
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

// --- Story page ------------------------------------------------------------

class StoryPage extends OrvoWidget {
  const StoryPage(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context, Ref ref) {
    // One node per story (ADR-0021): never another story's data.
    final value = ref.watch(thread(id));
    final current = value.valueOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(current?.story.title ?? 'Story')),
      body: switch (value) {
        _ when current != null => ListView(
          key: const Key('thread'),
          children: [
            StoryHeader(current.story),
            const Divider(),
            if (current.comments.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No comments yet', key: Key('no-comments')),
              ),
            for (final comment in current.comments)
              CommentTile(comment, depth: 0),
          ],
        ),
        AsyncError(:final error) => ErrorView(
          message: '$error',
          onRetry: () => reloadItems(ref),
        ),
        _ => const Center(
          child: CircularProgressIndicator(key: Key('thread-loading')),
        ),
      },
    );
  }
}

class StoryHeader extends StatelessWidget {
  const StoryHeader(this.story, {super.key});

  final Item story;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(story.title ?? '', style: theme.textTheme.titleLarge),
          if (story.url != null)
            InkWell(
              key: const Key('copy-link'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: story.url!));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Link copied')));
              },
              child: Text(
                story.url!,
                style: TextStyle(color: theme.colorScheme.primary),
              ),
            ),
          if (story.text != null) ...[
            const SizedBox(height: 8),
            Text(plainText(story.text!)),
          ],
          const SizedBox(height: 8),
          Text(
            '${story.score} points · ${story.descendants} comments',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class CommentTile extends OrvoWidget {
  const CommentTile(this.comment, {required this.depth, super.key});

  final Item comment;
  final int depth;

  @override
  Widget build(BuildContext context, Ref ref) {
    final theme = Theme.of(context);
    final shown = ref.watch(repliesShown(comment.id));
    final loaded = shown ? ref.watch(repliesOf(comment.id)) : null;
    final now = ref.container.clock();
    return Padding(
      key: Key('comment-${comment.id}'),
      padding: EdgeInsets.only(left: 12.0 + depth * 12, right: 12, top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${comment.by ?? '?'} · ${ago(comment.time, now)}',
            style: theme.textTheme.labelMedium,
          ),
          Text(plainText(comment.text ?? '')),
          if (comment.kids.isNotEmpty)
            switch (loaded) {
              null => TextButton(
                key: Key('replies-${comment.id}'),
                onPressed: () => ref.set(repliesShown(comment.id).to(true)),
                child: Text(
                  '${comment.kids.length} '
                  '${comment.kids.length == 1 ? 'reply' : 'replies'}',
                ),
              ),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final reply in value)
                    CommentTile(reply, depth: depth + 1),
                ],
              ),
              AsyncError(:final error) => TextButton(
                onPressed: () => reloadItems(ref),
                child: Text('Could not load replies: $error. Retry'),
              ),
              _ => const Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            },
        ],
      ),
    );
  }
}

/// HN comment HTML as plain text: paragraphs become blank lines, tags are
/// dropped and the entities HN uses are decoded.
String plainText(String html) => html
    .replaceAll('<p>', '\n\n')
    .replaceAll(RegExp('<[^>]*>'), '')
    .replaceAll('&quot;', '"')
    .replaceAll('&#x27;', "'")
    .replaceAll('&#x2F;', '/')
    .replaceAll('&gt;', '>')
    .replaceAll('&lt;', '<')
    .replaceAll('&amp;', '&');

// --- Search ----------------------------------------------------------------

class SearchPage extends OrvoWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            key: const Key('search-field'),
            decoration: const InputDecoration(
              hintText: 'Search stories',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (text) => ref.run(typeSearch, text),
          ),
        ),
        const Expanded(child: SearchResults()),
      ],
    );
  }
}

class SearchResults extends OrvoWidget {
  const SearchResults({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final value = ref.watch(searchResults);
    final hits = value.valueOrNull;
    final now = ref.container.clock();
    return Column(
      children: [
        if (value.isLoading)
          const LinearProgressIndicator(key: Key('search-loading')),
        if (value case AsyncError(:final error))
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('Search failed: $error', key: const Key('error')),
          ),
        Expanded(
          child: ListView(
            key: const Key('search-list'),
            children: [
              for (final hit in hits ?? const <SearchHit>[])
                ListTile(
                  key: Key('hit-${hit.id}'),
                  title: Text(hit.title),
                  subtitle: Text(
                    '${hit.points} points · ${hit.author ?? '?'} · '
                    '${ago(hit.createdAt, now)} · ${hit.comments} comments',
                  ),
                  onTap: () => openStory(context, ref, hit.id),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// --- Saved -----------------------------------------------------------------

class SavedPage extends OrvoWidget {
  const SavedPage({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final saved = ref.watch(bookmarks);
    if (saved.isEmpty) {
      return const Center(
        child: Text('No saved stories', key: Key('saved-empty')),
      );
    }
    return ListView(
      key: const Key('saved-list'),
      children: [for (final story in saved) StoryTile(story)],
    );
  }
}
