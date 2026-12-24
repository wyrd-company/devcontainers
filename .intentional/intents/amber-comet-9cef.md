---
ansible: minor
---

Security: a user of the container who is not root could get root through ansible-setup and ansible-sync, by putting a command in a directory of theirs that is on the container's PATH, or through BASH_ENV. A playbook that runs as root now gets a fixed PATH and none of the variables that make interpreters load code. A task that runs as another user and needs the container's PATH can read it from /run/s6/container_environment/PATH; the README has an example.
