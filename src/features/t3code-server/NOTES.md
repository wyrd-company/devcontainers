[T3 Code](https://t3.codes/)'s native update launcher runs under [s6-overlay](https://github.com/just-containers/s6-overlay) as the service user with `${HOME}/.t3` as its base directory. Connected clients can update compatible servers without sudo. T3 records the active version in `runtime/service-state.json`; the CLI follows that state. Legacy runtimes use `runtime/selected-version` and run directly.

`sudo t3code-server-update [version]` updates the server and launcher locally. `--no-restart` queues a runtime for the next start; `--force` reinstalls it while stopped. `t3code-server-update --status` shows active, queued and installed versions. Pending native updates recover before local maintenance. A native version change expires an older queued request. Local maintenance leaves a stopped service stopped and reuses cached runtimes unless forced. Local updates and downgrades do not provide native database rollback.

The native launcher passes host, port, mode and base directory through environment variables because it does not forward server flags. Release archives contain a standalone binary. [npm](https://www.npmjs.com/) runtimes exec the platform binary directly so s6 stops both launcher and server without leaving a [Node.js](https://nodejs.org/) shim's child behind.

Mount the service user's whole `${HOME}/.t3` directory to preserve runtime and application state across rebuilds. No mount is declared automatically.

The installer installs the libraries and fonts T3's headless browser needs (`browserDependencies`). `t3 browser setup` runs the Feature's root-owned script, and `sudo t3 browser setup` installs what is missing; upstream's command would run user-writable code as root. It runs T3's Chrome as the service user to report whether Chrome's sandbox can start. The sandbox needs the container's host to allow the namespaces Chrome creates: under Docker, Docker's default seccomp profile plus four rules, each with its system call's own mask. See README, Browser.

Mint a pairing code manually under the service user's home context:

```bash
sudo -u vscode t3 auth pairing create --base-dir /home/vscode/.t3
```

[Codex](https://github.com/openai/codex) is intentionally not installed by this Feature. Add `ghcr.io/wyrd-company/devcontainers/codex-cli:1` separately when needed.

When the [Ansible](https://www.ansible.com/) Feature is installed, T3 Code starts only after the `ansible-setup` s6-rc oneshot finishes, and does not start if it fails. Without Ansible, startup does not change.

## Trademarks

This feature is not affiliated with or endorsed by T3 Tools Inc. T3 Code and its logo are trademarks of T3 Tools Inc. All trademarks and copyrights belong to their holders. The logo is used only to identify the software that this feature installs.

Logo: the T3 mark from [T3Mark.svg](https://github.com/pingdotgg/t3code/blob/d414cb51032f302c268ebd11a486240139dfd3c0/apps/mobile/assets/widget/T3Mark.svg) (MIT). No trademark terms are published.
