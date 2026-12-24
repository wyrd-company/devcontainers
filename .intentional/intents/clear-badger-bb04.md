---
base: patch
---

Security: a user of the container who is not root could get root through the image's health check or the start script of the D-Bus service, by putting a command in a directory of theirs that is on the container's PATH. Both now use a fixed PATH.
