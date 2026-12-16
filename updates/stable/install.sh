#!/bin/sh
# Installs or upgrades sw8shop for this user from the files beside this script.
#   sh install.sh         the command line tool
#   sh install.sh --app   also sw8shop.app
# The Claude addon becomes available too. Nothing starts it or enables it in a project.
set -eu
case "${1-}" in '' | --app) ;; *) echo "usage: sh install.sh [--app]" >&2; exit 2 ;; esac
[ "$(uname -s)-$(uname -m)" = Darwin-arm64 ] || { echo "this build needs a Mac with Apple silicon" >&2; exit 1; }
cd "$(dirname "$0")"
bin=$HOME/.local/bin
apps=$HOME/Applications
cli=$bin/sw8shop
app=$apps/sw8shop.app
ready=${SW8SHOP_HOME:-$HOME/.sw8shop}/ready

fail() { echo "sw8shop: $1" >&2; exit 1; }
unpack() {
  awk -v f="$1" '$2 == f' SHA256SUMS | shasum -a 256 -c - >/dev/null 2>&1 || fail "$1 is damaged or missing"
  tar -xzf "$1" -C "$2"
}
silent_terminals() { grep '^not answering: ' || true; }

new= new_app= new_addon= running= swapping= installed=
finish() {
  code=$?
  trap - EXIT
  if [ -n "$swapping" ] && [ -z "$installed" ]; then
    echo "sw8shop: the installation failed, going back to the earlier version" >&2
    # What is no longer in the staging folder has been installed.
    if [ ! -e "$new/sw8shop" ]; then
      "$cli" daemon stop >/dev/null 2>&1 || true
      if [ -e "$new/old" ]; then mv -f "$new/old" "$cli"; else rm -f "$cli"; fi
    fi
    if [ -n "$new_app" ] && [ ! -e "$new_app/sw8shop.app" ]; then rm -rf "$app"; fi
    if [ -n "$new_app" ] && [ -e "$new_app/old.app" ]; then mv "$new_app/old.app" "$app"; fi
    old=$cli
    [ -x "$old" ] || old=$app/Contents/MacOS/sw8shop
    if [ -n "$running" ] && [ -x "$old" ]; then "$old" daemon start >&2 || true; fi
  fi
  rm -rf ${new:+"$new"} ${new_app:+"$new_app"} ${new_addon:+"$new_addon"}
  exit "$code"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM

# Everything is unpacked and checked before anything changes, on the volume of its target, so that each
# `mv` is a rename. A running program keeps its old file.
mkdir -p "$bin"
new=$(mktemp -d "$bin/.sw8shop-XXXXXX")
unpack sw8shop-0.1.1-macos-arm64.tar.gz "$new"
"$new/sw8shop" --version >/dev/null
if [ "${1-}" = --app ]; then
  mkdir -p "$apps"
  new_app=$(mktemp -d "$apps/.sw8shop-XXXXXX")
  unpack sw8shop-app-0.1.1-macos-arm64.tar.gz "$new_app"
  codesign --verify --deep --strict "$new_app/sw8shop.app"
fi
(umask 077 && mkdir -p "$ready")
# The daemon skips a name with a dot.
new_addon=$(mktemp -d "$ready/.claude-XXXXXX")
# It has a version of its own.
unpack "$(awk '$2 ~ /^sw8shop-addon-claude-.*\.tar\.gz$/ { print $2 }' SHA256SUMS)" "$new_addon"

# The installed tool speaks the protocol of the running daemon. Without one, the daemon is of the app.
old=$cli
[ -x "$old" ] || old=$new/sw8shop
if before=$("$old" daemon status 2>/dev/null); then
  before=$(echo "$before" | silent_terminals)
  running=1
fi

[ ! -e "$cli" ] || cp -p "$cli" "$new/old"
swapping=1
[ -z "$running" ] || "$old" daemon stop >/dev/null
mv -f "$new/sw8shop" "$cli"
if [ -n "$new_app" ]; then
  [ ! -e "$app" ] || mv "$app" "$new_app/old.app"
  mv "$new_app/sw8shop.app" "$app"
fi
if [ -n "$running" ]; then
  # Terminals live on without a daemon. A new daemon that cannot talk to one of them is not acceptable.
  started=$("$cli" daemon start) || fail "the new daemon does not start"
  lost=$(echo "$started" | silent_terminals | grep -vxF "${before:-none}" || true)
  [ -z "$lost" ] || fail "the new daemon cannot reach live terminals: $lost"
fi
installed=1

# At its start the daemon installs what is in this folder and removes it.
[ ! -e "$ready/claude" ] || mv "$ready/claude" "$new_addon/old"
mv "$new_addon/sw8shop-addon-claude" "$ready/claude"
if [ -n "$running" ]; then
  if "$cli" addon install "$ready/claude" >/dev/null; then rm -rf "$ready/claude"
  else echo "the Claude addon was not updated, see above" >&2; fi
fi

echo "installed $("$cli" --version) in $bin"
[ -z "$new_app" ] || echo "installed $app. Quit and open it again if it is running"

# No shell profile is changed. A link in a usual folder of the PATH does the same.
case ":$PATH:" in
  *":$bin:"*) ;;
  *)
    for dir in "$HOME/bin" /opt/homebrew/bin /usr/local/bin; do
      case ":$PATH:" in *":$dir:"*) ;; *) continue ;; esac
      [ ! "$dir/sw8shop" -ef "$cli" ] || break
      if [ -w "$dir" ] && [ ! -e "$dir/sw8shop" ] && [ ! -L "$dir/sw8shop" ] && ln -s "$cli" "$dir/sw8shop"; then
        echo "linked $dir/sw8shop"
        break
      fi
    done
    ;;
esac
found=$(command -v sw8shop || true)
if [ -z "$found" ]; then
  echo "To run sw8shop by name, paste this and open a new terminal:"
  echo "  echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >>~/.zprofile"
elif [ ! "$found" -ef "$cli" ]; then
  echo "another sw8shop comes first in your PATH: $found"
fi
