#!/bin/sh
# Installs or upgrades sw8shop for this user from the files beside this script.
#   sh install.sh          the command line tool
#   sh install.sh --app    also sw8shop.app
#   --link                 also a link in a writable folder of the PATH, for the public installer only
# The last line says what happened: `installed sw8shop <version>`, or `sw8shop: <why>` with exit 1.
set -eu
with_app= link=
for arg; do
  case "$arg" in
    --app) with_app=1 ;;
    --link) link=1 ;;
    *) echo "usage: sh install.sh [--app] [--link]" >&2; exit 2 ;;
  esac
done
cd "$(dirname "$0")"
bin=$HOME/.local/bin
apps=$HOME/Applications
cli=$bin/sw8shop
app=$apps/sw8shop.app

why=
fail() { why=$1; exit 1; }
unpack() {
  awk -v f="$1" '$2 == f' SHA256SUMS | shasum -a 256 -c - >/dev/null 2>&1 || fail "$1 is damaged or missing"
  tar -xzf "$1" -C "$2"
}

new= new_app= running= swapping= installed=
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
    if [ -n "$running" ] && ! { [ -x "$old" ] && "$old" project ls >/dev/null; }; then
      why="${why:-the installation failed}, and the daemon is stopped: run any sw8shop command on this Mac, or open the app"
    fi
  fi
  rm -rf ${new:+"$new"} ${new_app:+"$new_app"}
  [ "$code" = 0 ] || echo "sw8shop: ${why:-the installation failed}" >&2
  exit "$code"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM

# Everything is unpacked and checked before anything changes, on the volume of its target, so that each
# `mv` is a rename. A running program keeps its old file.
mkdir -p "$bin"
new=$(mktemp -d "$bin/.sw8shop-XXXXXX")
unpack sw8shop-0.1.11-macos-arm64.tar.gz "$new"
"$new/sw8shop" --version >/dev/null
if [ -n "$with_app" ]; then
  mkdir -p "$apps"
  new_app=$(mktemp -d "$apps/.sw8shop-XXXXXX")
  unpack sw8shop-app-0.1.11-macos-arm64.tar.gz "$new_app"
  codesign --verify --deep --strict "$new_app/sw8shop.app"
fi

# The installed tool speaks the protocol of the running daemon. Without one, the daemon is of the app.
old=$cli
[ -x "$old" ] || old=$new/sw8shop
if "$old" daemon status >/dev/null 2>&1; then running=1; fi
# No command starts the daemon over SSH or from a terminal of sw8shop, so it would stay stopped. The daemon
# installs by itself with `sw8shop update`.
if [ -n "$running" ] && [ -n "${SSH_CONNECTION-}${SW8SHOP_TERMINAL-}" ]; then
  fail "over SSH or in a terminal of sw8shop, update with: sw8shop update"
fi

[ ! -e "$cli" ] || cp -p "$cli" "$new/old"
swapping=1
[ -z "$running" ] || "$old" daemon stop >/dev/null
mv -f "$new/sw8shop" "$cli"
if [ -n "$new_app" ]; then
  [ ! -e "$app" ] || mv "$app" "$new_app/old.app"
  mv "$new_app/sw8shop.app" "$app"
fi
# Any command but `daemon status` and `daemon stop` starts the daemon.
# Its error may name a manual step, and the last line carries it to the user.
if [ -n "$running" ] && ! err=$("$cli" project ls 2>&1 >/dev/null); then
  err=${err#sw8shop: }
  fail "${err:-the new daemon does not start}"
fi
installed=1

[ -z "$new_app" ] || echo "installed $app. A running window takes it when you open it again"

# No shell profile is changed. A link in a usual folder of the PATH does the same.
case ":$PATH:" in
  *":$bin:"*) ;;
  *)
    for dir in ${link:+"$HOME/bin" /opt/homebrew/bin /usr/local/bin}; do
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
echo "installed $("$cli" --version)"
