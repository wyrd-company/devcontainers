# Docker (Docker-in-Docker) (docker-in-docker)

Creates child containers using [Docker](https://www.docker.com/) daemons supervised as native [s6-overlay](https://github.com/just-containers/s6-overlay) services.

`containerd` and `dockerd` run as root and do not get the container's environment, because it can name files that a user can write. They get a fixed `PATH` of system directories and the proxy variables `HTTP_PROXY`, `HTTPS_PROXY` and `NO_PROXY`, in upper and lower case. Members of the `docker` group control the daemon, and through it they can act as root in the container.

## Example Usage

```json
"features": {
    "ghcr.io/wyrd-company/devcontainers/docker-in-docker:1": {}
}
```

## Options

| Options Id                 | Description                                                                                                                                                                                                                                                                | Type    | Default Value |
| -------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------- | ------------- |
| version                    | Select or enter a Docker/[Moby](https://mobyproject.org/) Engine version. (Availability can vary by OS version.)                                                                                                                                                           | string  | latest        |
| moby                       | Install Microsoft-packaged Moby instead of Docker CE when the complete package set is available                                                                                                                                                                            | boolean | false         |
| mobyBuildxVersion          | Install a specific version of moby-buildx when using Moby                                                                                                                                                                                                                  | string  | latest        |
| dockerDashComposeVersion   | Default version of [Docker Compose](https://docs.docker.com/compose/) (v1, v2, latest or none)                                                                                                                                                                             | string  | latest        |
| azureDnsAutoDetection      | Allow automatically setting the dockerd DNS server when the installation script detects it is running in [Azure](https://azure.microsoft.com/)                                                                                                                             | boolean | true          |
| dockerDefaultAddressPool   | Define default address pools for Docker networks. e.g. base=192.168.0.0/16,size=24                                                                                                                                                                                         | string  | -             |
| installDockerBuildx        | Install [Docker Buildx](https://github.com/docker/buildx)                                                                                                                                                                                                                  | boolean | true          |
| installDockerComposeSwitch | Install [Compose Switch](https://github.com/docker/compose-switch) (provided docker compose is available) which is a replacement to the Compose V1 docker-compose (python) executable. It translates the command line into Compose V2 docker compose then runs the latter. | boolean | false         |
| disableIp6tables           | Disable ip6tables (this option is only applicable for Docker versions 27 and greater)                                                                                                                                                                                      | boolean | false         |
| iptablesSwitchAtRuntime    | If true, the [iptables](https://www.netfilter.org/projects/iptables/) alternative is selected by the s6 preparation service at container start. Useful when the desired iptables backend depends on the host kernel at runtime rather than at build time.                  | boolean | true          |

## Customizations

### [VS Code](https://code.visualstudio.com/) Extensions

- [`ms-azuretools.vscode-containers`](https://marketplace.visualstudio.com/items?itemName=ms-azuretools.vscode-containers)

## Limitations

The image must use s6-overlay 3 with `/init` as its entrypoint. Set `"overrideCommand": false` in `devcontainer.json` so s6 remains PID 1. Docker CE is the default; `"moby": true` is an explicit opt-in and fails when the complete Moby package set is unavailable.

This docker-in-docker Dev Container Feature is roughly based on the [official docker-in-docker wrapper script](https://github.com/moby/moby/blob/master/hack/dind) that is part of the [Moby project](https://mobyproject.org/). With this in mind:

- As the name implies, the Feature is expected to work when the host is running Docker (or the OSS Moby container engine it is built on). It may be possible to get running in other container engines, but it has not been tested with them.
- The host and the container must be running on the same chip architecture. You will not be able to use it with an emulated x86 image with Docker Desktop on an Apple Silicon Mac, like in this example:
  ```
  FROM --platform=linux/amd64 mcr.microsoft.com/devcontainers/typescript-node:16
  ```
  See [Issue #219](https://github.com/devcontainers/features/issues/219) for more details.

## OS Support

This Feature should work on recent versions of Debian/Ubuntu-based distributions with the `apt` package manager installed.

[`bash`](https://www.gnu.org/software/bash/) is required to execute the `install.sh` script.

---

_Note: This file was auto-generated from the [devcontainer-feature.json](https://github.com/devcontainers/features/blob/main/src/docker-in-docker/devcontainer-feature.json). Add additional notes to a `NOTES.md`._

## Ansible

When the [Ansible](https://www.ansible.com/) Feature is installed, Docker starts only after the `ansible-setup` s6-rc oneshot finishes. If the oneshot fails, Docker does not start. This Feature declares `installsAfter` for the Ansible Feature, so that the `ansible-setup` service definition exists when this installer runs. The installer adds the dependency only when that definition exists. Without Ansible, startup does not change. The preparation oneshot waits, so [containerd](https://containerd.io/) and `dockerd` also wait.

## Trademarks

This feature is not affiliated with or endorsed by Docker, Inc. Docker and its logo are trademarks of Docker, Inc. All trademarks and copyrights belong to their holders. The logo is used only to identify the software that this feature installs.

Logo: the Docker mark from the [Docker media resources](https://www.docker.com/company/newsroom/media-resources/) (`docker-mark-ocean-blue.svg`).
