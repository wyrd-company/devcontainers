# OpenBao Agent

> **Deprecated:** This Feature is no longer maintained and will not receive further updates or support. Existing published versions remain available.

Installs the official [OpenBao](https://openbao.org/) `bao` binary and runs `bao agent` as an [s6-overlay](https://github.com/just-containers/s6-overlay) longrun service. The Feature requires a Debian/Ubuntu image with s6-overlay 3 and supports `amd64` and `arm64`.

OpenBao Agent runs as `root` by default. Rendered secret files reach other Features through the `openbao-secrets` group. Set `serviceUser` to override: `automatic` prefers the remote user, container user, `vscode`, then `root`, and a user name selects that user. Authentication inputs must be readable, and template destinations and token sinks writable, by the selected user. A service that runs as `root` does not get the container's environment, because it can name files that another user can write. Files that it reads, such as its configuration, must be writable only by root. It gets a fixed `PATH` of system directories, the time zone, locale and proxy variables, `BAO_ADDR`, `BAO_NAMESPACE`, `VAULT_ADDR` and `VAULT_NAMESPACE`.

## Configuration

The Feature does not create an Agent configuration or choose an authentication method. Supply the configuration as a read-only mount at `/etc/openbao/agent.hcl`:

```json
{
  "image": "ghcr.io/wyrd-company/devcontainers/base:noble",
  "overrideCommand": false,
  "features": {
    "ghcr.io/wyrd-company/devcontainers/openbao-agent:2": {}
  },
  "mounts": [
    "source=/etc/openbao-agent/agent.hcl,target=/etc/openbao/agent.hcl,type=bind,readonly"
  ]
}
```

The source is a file on the host that only root can write. Do not mount one from the workspace folder while the service runs as `root`: the user can edit it there, and the Agent writes files and can run commands as its configuration says. For a configuration in the workspace, set `serviceUser` to `automatic`.

The service fails closed when the configuration is absent or unreadable. The file and every authentication input it references must be readable by `serviceUser`. Template destinations and token sinks must be writable by that user.

Use `configPath` when the configuration must be mounted elsewhere:

```json
{
  "features": {
    "ghcr.io/wyrd-company/devcontainers/openbao-agent:2": {
      "configPath": "/workspace-config/openbao-agent.hcl"
    }
  }
}
```

See the [OpenBao Agent documentation](https://openbao.org/docs/agent-and-proxy/agent/) for configuration syntax and supported auto-auth methods.

## Secret files for other Features

The [OpenTelemetry Collector](https://opentelemetry.io/docs/collector/) (`opentelemetry-collector`) and [Dagu](https://dagu.sh/) (`dagu`) Features load `/run/openbao/secrets/<feature-id>.env` before they start their service. The [Vector](https://vector.dev/) Feature stopped reading `vector.env` in version 2 and reads secrets from OpenBao with the base image's `bao-secret`; remove any template that still writes that file. The Agent configuration decides which files exist: add one `template` whose `destination` is that path.

```hcl
template {
  destination = "/run/openbao/secrets/opentelemetry-collector.env"
  perms       = "0640"
  contents    = <<-EOT
    {{ with secret "secret/data/sample-application" -}}
    SAMPLE_API_TOKEN={{ .Data.data.token }}
    {{- end }}
  EOT
}
```

Each line is `NAME=value`. The value is literal text to the end of the line and is not shell syntax. Lines that start with `#` are comments. A variable that the container environment already sets keeps its container value.

| Item                                    | Purpose                                                                                                  |
| --------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| `/run/openbao/secrets`                  | Render directory. Owner `serviceUser`, group `openbao-secrets`, mode `2750`. Emptied at container start. |
| `openbao-secrets` group                 | Read access to rendered files. Features that load a secret file add their service user to this group.    |
| `openbao-wait-for-secrets <feature-id>` | Blocks until the file for that Feature is readable. Returns at once when no template names the file.     |
| `openbao-secrets` s6 oneshot            | Creates the render directory before the Agent and the consuming services start.                          |

`openbao-wait-for-secrets` reads the Agent configuration at `configPath` and looks for a `destination` assignment whose value is exactly that path, in HCL or JSON form. Comments, heredoc bodies, string contents, and longer paths that contain the conventional one do not count. The consuming service user must be able to read the configuration; when it cannot, the helper logs the condition and does not wait. The wait has no time limit, so a service whose secret cannot be rendered stays down and the helper logs one line each second. A file that exists but is not readable by the service user stops the service with an error.

A service reads its secret file once, at start. Restart the service after a secret changes:

```sh
sudo /command/s6-svc -r /run/service/opentelemetry-collector
```

## Options

| Option        | Type   | Default                  | Description                                                       |
| ------------- | ------ | ------------------------ | ----------------------------------------------------------------- |
| `version`     | string | `latest`                 | OpenBao release version, with or without the upstream `v` prefix. |
| `serviceUser` | string | `root`                   | User account that runs OpenBao Agent; see above for the override. |
| `configPath`  | string | `/etc/openbao/agent.hcl` | Absolute path to the user-supplied Agent configuration file.      |

For `latest`, the installer selects the newest stable release containing a Linux archive for the current architecture. Archives come from the official `openbao/openbao` GitHub releases and are verified against the published `checksums.txt` file.

## Service operation

The s6 supervisor remains root-controlled. A user with sudo access can restart the Agent after changing its configuration:

```sh
sudo /command/s6-svc -r /run/service/openbao-agent
```

The installed command is `bao`. The Feature does not create a `vault` alias because an existing HashiCorp Vault installation may own that command.

## Ansible

When the [Ansible](https://www.ansible.com/) Feature is installed, the `openbao-agent` service starts only after the `ansible-setup` s6-rc oneshot finishes. If the oneshot fails, the `openbao-agent` service does not start. This Feature declares `installsAfter` for the Ansible Feature, so that the `ansible-setup` service definition exists when this installer runs. The installer adds the dependency only when that definition exists. Without Ansible, startup does not change. The `openbao-secrets` oneshot only creates the secret directory and group. It does not wait, so that other Features can find the directory at their own start.

## Trademarks

This feature is not affiliated with or endorsed by OpenBao a Series of LF Projects, LLC. OpenBao and its logo are trademarks of OpenBao a Series of LF Projects, LLC. All trademarks and copyrights belong to their holders. The logo is used only to identify the software that this feature installs.

The OpenBao logo is from the [OpenBao artwork](https://github.com/openbao/artwork) and is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

Logo: the OpenBao icon from [favicon.svg](https://github.com/openbao/openbao/blob/1d58653b0c00e53484de5af18f20679d78b9fb28/website/public/img/favicon.svg) (MPL-2.0 repository).
