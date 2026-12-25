#!/bin/bash
# Builds Mini Josh on this Mac and puts it in your own Applications folder.
cd "$(dirname "$0")" || exit 1
say_and_stop() { echo; echo "$1"; exit 1; }

[ "$(uname)" = Darwin ] || say_and_stop "This is for a Mac."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 12 ] || say_and_stop "Mini Josh needs macOS 12 or newer."

if ! xcode-select -p >/dev/null 2>&1; then
  xcode-select --install
  say_and_stop "Your Mac needs Apple's free Command Line Tools. Click Install in the window that just opened, wait for it to finish, then run this again."
fi

APP="$HOME/Applications/Mini Josh.app"
NEW="$(mktemp -d)/Mini Josh.app"
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources" "$HOME/Applications"

echo "Building Mini Josh (about a minute)..."
build() {   # $1 = SDK folder, or empty for the Mac's default
  if [ -n "$1" ]; then export SDKROOT="$1"; else unset SDKROOT; fi
  echo "== SDK: ${1:-default}" >> build.log
  xcrun swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos12.0" \
    Sources/*.swift -o "$NEW/Contents/MacOS/MiniJosh" >> build.log 2>&1
}

: > build.log
OK=no
build "" && OK=yes
if [ $OK = no ] && grep -q "SDK is not supported by the compiler" build.log; then
  # Apple's tools are sometimes half-updated: the newest SDK doesn't match the compiler.
  # An older SDK is usually still there, so try each one.
  echo "Trying another way, please wait..."
  for sdk in $(ls -d "$(xcode-select -p)"/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -r); do
    if build "$sdk"; then OK=yes; break; fi
  done
fi
unset SDKROOT
if [ $OK = no ]; then
  echo; grep "error:" build.log | sort -u | head -8
  cp build.log "$HOME/Downloads/MiniJosh-build.log" 2>/dev/null
  if grep -q "SDK is not supported by the compiler" build.log; then
    say_and_stop "Apple's Command Line Tools on this Mac are out of step. Open System Settings > General > Software Update, install any Command Line Tools update, then run this again."
  fi
  say_and_stop "The build failed. Send Claude the lines above. The full log is MiniJosh-build.log in your Downloads."
fi

cp Resources/* "$NEW/Contents/Resources/"
cp Info.plist "$NEW/Contents/Info.plist"
xattr -cr "$NEW"
codesign --force -s - "$NEW" >> build.log 2>&1 || say_and_stop "Signing failed. Send Claude the file build.log."

# When he updates himself, he restarts himself too.
if [ -z "$MINIJOSH_UPDATE" ]; then pkill -x MiniJosh; sleep 1; fi
rm -rf "$APP"
mv "$NEW" "$APP" || say_and_stop "Could not put Mini Josh in your Applications folder."
[ -n "$MINIJOSH_UPDATE" ] && exit 0
open "$APP"
echo "Done! Look at the bottom right of your screen."
