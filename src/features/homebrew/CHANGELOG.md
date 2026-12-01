# Changelog

## 1.0.0

Graduates from `0.x` to `1.0.0`.

### Breaking

- Adds the Homebrew Feature. It installs Homebrew in `/home/linuxbrew/.linuxbrew` for the Dev Container user, as `meaningful-ooo/devcontainer-features/homebrew` does, but does not clone homebrew/core: Homebrew installs formulae from its JSON API, which saves the image over a gigabyte and minutes of build time.
