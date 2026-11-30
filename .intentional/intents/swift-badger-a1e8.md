---
homebrew:
  bump: major
  graduate: true
---

Adds the Homebrew Feature. It installs Homebrew in `/home/linuxbrew/.linuxbrew` for the Dev Container user, as `meaningful-ooo/devcontainer-features/homebrew` does, but does not clone homebrew/core: Homebrew installs formulae from its JSON API, which saves the image over a gigabyte and minutes of build time.
