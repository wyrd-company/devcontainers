---
docker-in-docker: patch
---

Security: a user of the container who is not root could get root through the start scripts of the Docker services, by putting a command in a directory of theirs that is on the container's PATH, or through BASH_ENV. The scripts, containerd and dockerd now use a fixed PATH, and the daemons get only the proxy variables of the container. The user no longer owns /usr/libexec/docker, where dockerd looks for programs that it runs as root, only its cli-plugins directory. Members of the docker group still control the Docker daemon, which runs as root.
