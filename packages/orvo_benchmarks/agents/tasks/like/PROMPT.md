Build the state of the like buttons in a list of posts. No post is liked at the start.

- `toggle` likes a post, or takes the like back. The screen changes at once, before the server has answered.
- `likedCount` is the number of posts that show as liked.
- If the server refuses, that post goes back to what the server has, and `error` has the error.
- Several posts can be on their way to the server at the same time. A failure of one post does not change another.
- When somebody taps the same post again quickly, the last tap wins: once everything has settled, the server has what the screen shows.
