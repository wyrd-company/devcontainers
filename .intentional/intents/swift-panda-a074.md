---
caddy: patch
codex-cli: patch
dagu: patch
docker-outside-of-docker: patch
openbao-agent: patch
openobserve: patch
opentelemetry-collector: patch
sshd: patch
t3code-server: patch
---

Security: a user of the container who is not root could get root through the service's start script, by putting a command in a directory of theirs that is on the container's PATH, or through BASH_ENV. The script now uses a fixed PATH and loads the container's environment only for the service itself. A service that runs as root gets a fixed PATH and none of the variables that make interpreters load code.
