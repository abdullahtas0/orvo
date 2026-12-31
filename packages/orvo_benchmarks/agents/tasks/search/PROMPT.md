Build the state of a search screen: results appear while the user types.

- `type` is called with the whole text of the box on every key press.
- Search once the user has stopped typing for 100 ms, not on every key.
- The results on the screen are for the latest text that was searched. The server is sometimes slow, and answers can arrive in another order than the requests. The answer to an older search is never shown, also not while the newer one is still running.
- While a newer search runs, the earlier results stay visible and `loading` is true.
- An empty box shows no results, sends no request and is not loading.
- If the latest search fails, `error` has the error and the earlier results stay. The next successful search clears it.
