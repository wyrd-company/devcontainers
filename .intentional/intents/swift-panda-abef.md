---
opencodex: patch
---

Security: a user of the container who is not root could get root through the service's start script, by putting a command in a directory of theirs that is on the container's PATH, or through BASH_ENV. In standalone mode they could also replace /run/opencodex/holds with a link and be given the directory it leads to. The script now uses a fixed PATH, loads the container's environment only for the service itself, and creates that directory as the service user. A service that runs as root gets a fixed PATH and none of the variables that make interpreters load code.
