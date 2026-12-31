Build the state of a checkout screen with one "Pay" button.

- `tapPay` is called on every tap. It sends the payment to the server.
- People tap twice when nothing seems to happen. A customer must not be charged twice for that: a tap while a payment runs does nothing.
- `paying` is true while the payment runs.
- When it succeeds, `receipt` has the receipt of the server.
- When it fails, `error` has the error, and the customer can tap again to retry. A new attempt clears the old error.
- After a payment has finished, the next tap is a new payment.
