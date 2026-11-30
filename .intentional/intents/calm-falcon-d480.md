---
t3code-server: minor
---

Install the libraries and fonts T3's headless browser needs (`browserDependencies`, on by default), and let the service user run `sudo t3 browser setup`, which runs a root-owned script instead of the user-writable T3 runtime. Chrome's sandbox also needs a host seccomp profile that allows user namespaces; see the README.
