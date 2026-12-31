Build the state of a chat's outbox. Messages can be written without a connection. The app starts offline; `setOnline` tells when that changes.

- A message written online is sent at once. A message written offline waits.
- Waiting messages are sent when the connection is back, one after another, in the order they were written, each of them once.
- `pending` has the messages that the server has not accepted yet, oldest first.
- Waiting messages survive a restart of the app: `store` is the device's storage. After a restart the app is offline again until `setOnline(true)`.
- If the connection breaks while a message is sent, `send` of the server throws. The message is not lost: it stays first and is sent again when `setOnline(true)` is called the next time.
