#!/bin/sh
# Installs or upgrades sw8shop for this user from the files beside this script.
#   sh install.sh          the command line tool
#   sh install.sh --app    also sw8shop.app
#   --link                 also a link in a writable folder of the PATH, for the public installer only
# The addons of the release become available too. Nothing starts them or enables them in a project.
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
[ "$(uname -s)-$(uname -m)" = Darwin-arm64 ] || { echo "this build needs a Mac with Apple silicon" >&2; exit 1; }
cd "$(dirname "$0")"
bin=$HOME/.local/bin
apps=$HOME/Applications
cli=$bin/sw8shop
app=$apps/sw8shop.app
home=${SW8SHOP_HOME:-$HOME/.sw8shop}
ready=$home/ready
# Like in update.sh. Each addon has a version of its own.
addon_files=$(awk '$2 ~ /^sw8shop-addon-[a-z0-9]+-[0-9][0-9A-Za-z.+-]*\.tar\.gz$/ { print $2 }' SHA256SUMS)

why=
fail() { why=$1; exit 1; }
unpack() {
  awk -v f="$1" '$2 == f' SHA256SUMS | shasum -a 256 -c - >/dev/null 2>&1 || fail "$1 is damaged or missing"
  tar -xzf "$1" -C "$2"
}
addon_id() { id=${1#sw8shop-addon-}; id=${id%%-*}; }

new= new_app= new_addons= running= swapping= installed=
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
    for file in $addon_files; do
      addon_id "$file"
      [ -e "$new_addons/sw8shop-addon-$id" ] || rm -rf "${ready:?}/$id"
      [ ! -e "$new_addons/old-$id" ] || mv "$new_addons/old-$id" "$ready/$id"
    done
    old=$cli
    [ -x "$old" ] || old=$app/Contents/MacOS/sw8shop
    if [ -n "$running" ] && [ -x "$old" ]; then "$old" daemon start >&2 || true; fi
  fi
  rm -rf ${new:+"$new"} ${new_app:+"$new_app"} ${new_addons:+"$new_addons"}
  [ "$code" = 0 ] || echo "sw8shop: ${why:-the installation failed}" >&2
  exit "$code"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM

# Everything is unpacked and checked before anything changes, on the volume of its target, so that each
# `mv` is a rename. A running program keeps its old file.
mkdir -p "$bin"
new=$(mktemp -d "$bin/.sw8shop-XXXXXX")
unpack sw8shop-0.1.6-macos-arm64.tar.gz "$new"
"$new/sw8shop" --version >/dev/null
if [ -n "$with_app" ]; then
  mkdir -p "$apps"
  new_app=$(mktemp -d "$apps/.sw8shop-XXXXXX")
  unpack sw8shop-app-0.1.6-macos-arm64.tar.gz "$new_app"
  codesign --verify --deep --strict "$new_app/sw8shop.app"
fi
(umask 077 && mkdir -p "$ready")
# The daemon skips a name with a dot.
new_addons=$(mktemp -d "$ready/.addons-XXXXXX")
for file in $addon_files; do
  addon_id "$file"
  unpack "$file" "$new_addons"
  [ -d "$new_addons/sw8shop-addon-$id" ] || fail "$file does not contain the addon $id"
done

# The signed list names the content of each addon, so that the daemon can show it as official. Only the
# daemon checks the signature. A rollback can leave it, it still names only signed content.
if [ -e SHA256SUMS.sig ]; then
  signed=$home/signed/0.1.6
  (umask 077 && mkdir -p "$signed" && cp release.json SHA256SUMS SHA256SUMS.sig "$signed/")
fi

# The installed tool speaks the protocol of the running daemon. Without one, the daemon is of the app.
old=$cli
[ -x "$old" ] || old=$new/sw8shop
if "$old" daemon status >/dev/null 2>&1; then running=1; fi

[ ! -e "$cli" ] || cp -p "$cli" "$new/old"
swapping=1
[ -z "$running" ] || "$old" daemon stop >/dev/null
mv -f "$new/sw8shop" "$cli"
if [ -n "$new_app" ]; then
  [ ! -e "$app" ] || mv "$app" "$new_app/old.app"
  mv "$new_app/sw8shop.app" "$app"
fi
# At its start the daemon installs what is in this folder and removes it, before it starts any agent.
for file in $addon_files; do
  addon_id "$file"
  [ ! -e "$ready/$id" ] || mv "$ready/$id" "$new_addons/old-$id"
  mv "$new_addons/sw8shop-addon-$id" "$ready/$id"
done
if [ -n "$running" ]; then
  "$cli" daemon start >/dev/null || fail "the new daemon does not start"
  for file in $addon_files; do
    addon_id "$file"
    [ ! -e "$ready/$id" ] || echo "the addon $id was not installed, it waits in $ready/$id" >&2
  done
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
