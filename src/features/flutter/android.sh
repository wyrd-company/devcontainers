#!/usr/bin/env bash

install_android_cmdline_tools() {
    # Revision 22.0 uses Java sdkmanager. Revisions 23.0 and 24.0 use an x86-64 Android CLI on Linux.
    # Google's https://dl.google.com/android/repository/repository2-4.xml lists SHA-1
    # 040d3996a65543d22ec4bf73e4c37aa37a8d4af4, which matches the download.
    # Homebrew records its SHA-256:
    # https://github.com/Homebrew/homebrew-cask/blob/1c940f64a49d2d6e2c7306c579d3723fb42145d4/Casks/a/android-commandlinetools.rb
    local archive="commandlinetools-linux-15859902_latest.zip"
    local checksum="4e4c464f145a7512b57d088ac6c278c03c9eea610886b35a5e0804e74eedf583"
    curl -fsSL "https://dl.google.com/android/repository/$archive" -o "$work/android.zip"
    printf '%s  %s\n' "$checksum" "$work/android.zip" | sha256sum -c -
    unzip -q "$work/android.zip" -d "$work/android"
    install -d "$ANDROID_HOME/cmdline-tools"
    mv "$work/android/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
}
