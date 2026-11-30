# Homebrew

Installs [Homebrew](https://brew.sh/) in `/home/linuxbrew/.linuxbrew` for the resolved Dev Container user: `vscode`, `node`, `codespace` or the UID 1000 user, in that order, else `root`. The prefix is owned by that user, so `brew install` and `brew update` run without `sudo`.

The Feature clones `Homebrew/brew` in full, so `brew update` works. It does not clone `homebrew/core`: Homebrew reads formulae and casks from its JSON API. Run `brew tap homebrew/core` in a container that needs the checkout, for example to edit a formula.

It sets `HOMEBREW_PREFIX`, `HOMEBREW_CELLAR`, `HOMEBREW_REPOSITORY`, and puts Homebrew's `bin` and `sbin` first on `PATH`, with its `man` and `info` pages on `MANPATH` and `INFOPATH`.

It derives from Meaningful's [Homebrew Feature](https://github.com/meaningful-ooo/devcontainer-features/tree/main/src/homebrew); `NOTES.md` lists the differences.

## Options

This Feature has no options.

## Example Usage

```json
{
  "features": {
    "ghcr.io/wyrd-company/devcontainers/homebrew:1": {}
  }
}
```

## Persisted state

The Feature declares no mounts. To share Homebrew's downloads between containers, bind a host folder to `~/.cache/Homebrew`.

## Trademarks

This feature is not affiliated with or endorsed by the Homebrew project. Homebrew and its logo are trademarks of the Homebrew project. All trademarks and copyrights belong to their holders. The logo is used only to identify the software that this feature installs.

Logo: the Homebrew mark from the [brew.sh repository](https://github.com/Homebrew/brew.sh/blob/main/assets/img/homebrew.svg) (`assets/img/homebrew.svg`).
