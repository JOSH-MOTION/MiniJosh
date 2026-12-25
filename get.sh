#!/bin/bash
# Installs Mini Josh on a Mac.
main() {
  local d; d="$(mktemp -d)" || exit 1
  echo "Downloading Mini Josh..."
  curl -fsSL "https://raw.githubusercontent.com/JOSH-MOTION/MiniJosh/main/downloads/Mini-Josh.zip" -o "$d/m.zip" ||
    curl -fsSL "https://cdn.jsdelivr.net/gh/JOSH-MOTION/MiniJosh@main/downloads/Mini-Josh.zip" -o "$d/m.zip" || { echo "Could not download. Check the internet and try again."; exit 1; }
  ditto -xk "$d/m.zip" "$d" && bash "$d/Mini Josh/install.command" < /dev/null
}
main
