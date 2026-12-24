---
ansible: minor
---

Security: a user of the container who is not root could get root through ansible-setup and ansible-sync, by putting a command in a directory of theirs that is on the container's PATH, or through BASH_ENV. A playbook that runs as root now gets a fixed PATH and only the container variables that the README lists. It can read any other variable as data from its file in /run/s6/container_environment; the README has an example for a task that needs the container's PATH.
