# Dev containers

Dev Container images, Templates, and Features published by Wyrd Company to GitHub Container Registry.

## Ubuntu image

`ghcr.io/wyrd-company/devcontainers/base` derives from Microsoft's Ubuntu Dev Container base and adds s6-overlay as PID 1. Its variants, tags, services and sudo policy are documented in [docs/user](docs/user/overview.md).

## T3 Code web client image

`ghcr.io/wyrd-company/t3code-web` contains the unmodified static web client. The [`wyrd-company/t3code`](https://github.com/wyrd-company/t3code) fork owns its build and publication. Versioned and `latest` tags support `amd64` and `arm64`.

## Ubuntu Template

Apply the Template using:

```text
ghcr.io/wyrd-company/devcontainers/ubuntu:1
```

It defaults to Ubuntu 24.04 LTS (`noble`) and can select Ubuntu 26.04 LTS (`resolute`).

## Features

- [`ghcr.io/wyrd-company/devcontainers/dart:1`](src/features/dart/README.md) — standalone Dart SDK
- [`ghcr.io/wyrd-company/devcontainers/flutter:1`](src/features/flutter/README.md) — Flutter with a Dart Feature dependency

- `ghcr.io/wyrd-company/devcontainers/codex-cli:2`
- `ghcr.io/wyrd-company/devcontainers/antigravity-cli:1`
- `ghcr.io/wyrd-company/devcontainers/claude-code-cli:1`
- `ghcr.io/wyrd-company/devcontainers/cursor-agent-cli:1`
- `ghcr.io/wyrd-company/devcontainers/grok-cli:1`
- `ghcr.io/wyrd-company/devcontainers/opencode-cli:1`
- `ghcr.io/wyrd-company/devcontainers/pi-coding-agent-cli:1`
- `ghcr.io/wyrd-company/devcontainers/opencodex:2`
- `ghcr.io/wyrd-company/devcontainers/t3code-server:2`
- `ghcr.io/wyrd-company/devcontainers/dagu:1`
- `ghcr.io/wyrd-company/devcontainers/openobserve:1` — deprecated
- `ghcr.io/wyrd-company/devcontainers/opentelemetry-collector:1`
- [`ghcr.io/wyrd-company/devcontainers/vector:2`](src/features/vector/README.md) — Vector pipelines hot-loaded from a directory
- `ghcr.io/wyrd-company/devcontainers/openbao-agent:2` — deprecated
- `ghcr.io/wyrd-company/devcontainers/go:1`
- [`ghcr.io/wyrd-company/devcontainers/homebrew:1`](src/features/homebrew/README.md) — Homebrew without the homebrew/core checkout
- `ghcr.io/wyrd-company/devcontainers/sshd:1`
- `ghcr.io/wyrd-company/devcontainers/docker-outside-of-docker:1`
- `ghcr.io/wyrd-company/devcontainers/docker-in-docker:1`
- `ghcr.io/wyrd-company/devcontainers/caddy:1`
- [`ghcr.io/wyrd-company/devcontainers/caddy-header-auth:1`](src/features/caddy-header-auth/README.md) — Unix-socket `forward_auth` server for Caddy header helpers
- `ghcr.io/wyrd-company/devcontainers/ansible:1`

The service Features require the Ubuntu base image above, or another image that uses s6-overlay 3 with `/init` as its entrypoint. Set `"overrideCommand": false` in `devcontainer.json` so the image command remains active. Docker CE is the default for both Docker Features; Microsoft-packaged Moby is available only as an explicit opt-in where its complete package set exists.

## Source layout

```text
src/
├── features/
├── images/
└── templates/
```

## Contributor Dev Container

The [repository's Dev Container](.devcontainer/devcontainer.json) uses Node.js 26. Rebuild an existing contributor container to pick up the configured version, then run `node --version` to confirm it reports `v26.x`. Run Feature tests in their own containers so they use the runtime each Feature declares.

## Releases

Feature and Template releases use the official Dev Container publishing action. Ubuntu images are rebuilt weekly and on relevant changes, published with provenance and Software Bill of Materials attestations, and retained with twelve dated rollback builds per variant.

See [Releasing Dev Container artifacts](docs/releasing.md) for the maintainer release and registry verification steps.
