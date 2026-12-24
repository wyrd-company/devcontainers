---
caddy-header-auth: patch
---

Security: a user of the container who is not root could get root through the service's start script, by putting a command in a directory of theirs that is on the container's PATH, or through BASH_ENV. The script now uses a fixed PATH and loads the container's environment only for the service itself. The installer refuses a socketPath below a directory that a user other than root can change. A service that runs as root gets a fixed PATH and only the container variables that the README lists.
