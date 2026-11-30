Installs [Homebrew](https://brew.sh/) in `/home/linuxbrew/.linuxbrew` for the resolved Dev Container user and puts `brew` on the `PATH`.

This Feature derives from Meaningful's [Homebrew Feature](https://github.com/meaningful-ooo/devcontainer-features/tree/main/src/homebrew) 2.0.5 under the MIT License. It keeps the upstream install prefix, environment and dependencies, and changes:

- **No homebrew/core checkout.** Upstream clones the full `Homebrew/homebrew-core` repository (over 1.5 GB) into the image. Homebrew has installed formulae from its JSON API by default since 4.0, so the checkout is only needed to edit or develop formulae; `brew tap --force homebrew/core` adds it when it is.
- **No `shallowClone` option.** It existed to shrink that checkout, and it also made `brew update` impossible.
- Debian and Ubuntu only, failing fast as root on any other distribution or architecture, with `[homebrew]` log lines.

Example usage:

```json
{
  "features": {
    "ghcr.io/wyrd-company/devcontainers/homebrew:1": {}
  }
}
```

## Trademarks

This feature is not affiliated with or endorsed by the Homebrew project. Homebrew and its logo are trademarks of the Homebrew project. All trademarks and copyrights belong to their holders. The logo is used only to identify the software that this feature installs.

Logo: the Homebrew mark from the [brew.sh repository](https://github.com/Homebrew/brew.sh/blob/main/assets/img/homebrew.svg) (`assets/img/homebrew.svg`).
