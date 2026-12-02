# Security policy

## Supported versions

The latest 1.x release receives fixes.

## Reporting a vulnerability

Please do not open a public issue for a security problem. Report it privately through GitHub: **Security → Report a vulnerability** on this repository ([private vulnerability reporting](https://github.com/abdullahtas0/orvo/security/advisories/new)). You will get a reply within a week; a fix and an advisory follow once the problem is confirmed.

orvo runs inside your app and makes no network requests of its own. The areas most relevant to security are value privacy in DevTools and observers (`sensitive` nodes, `describeValue`) and the DevTools extension.
