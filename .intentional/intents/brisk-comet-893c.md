---
vector: patch
---

Security: a user of the container who is not root could get root through the service's start script, by putting a command in a directory of theirs that is on the container's PATH, or through BASH_ENV. While the script repaired owners after a user ID change, they could also redirect the change to a file elsewhere. The script now uses a fixed PATH, loads the container's environment only for the service itself, and repairs owners without following a replaced path. Vector does not start until a repair succeeds, and a repair is refused when something is mounted inside the directory. A service that runs as root gets a fixed PATH and only the container variables that the README lists.
