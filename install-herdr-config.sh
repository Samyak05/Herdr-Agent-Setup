#!/usr/bin/env bash
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source_file="$here/herdr/config.toml"
target=${HERDR_CONFIG_PATH:-"$HOME/.config/herdr/config.toml"}

case "${1:-}" in
  "") replace=false ;;
  --replace) replace=true ;;
  *) echo "Usage: bash install-herdr-config.sh [--replace]" >&2; exit 2 ;;
esac

if [ "$replace" = true ]; then
  if [ -e "$target" ]; then
    backup="$target.bak-$(date +%Y%m%d-%H%M%S)"
    cp -p "$target" "$backup"
    mode=$(stat -c '%a' "$target")
  else
    mode=600
  fi
  mkdir -p "$(dirname "$target")"
  temporary=$(mktemp "$(dirname "$target")/.config.toml.XXXXXX")
  trap 'rm -f "$temporary"' EXIT
  install -m "$mode" "$source_file" "$temporary"
  mv "$temporary" "$target"
  trap - EXIT
  [ -z "${backup:-}" ] || printf 'Previous config backed up to %s\n' "$backup"
  printf 'Installed Herdr config at %s\n' "$target"
elif [ -e "$target" ]; then
  if cmp -s "$source_file" "$target"; then
    printf 'Herdr config already matches %s\n' "$target"
    exit 0
  fi
  printf 'Existing Herdr config preserved: %s\n' "$target" >&2
  printf 'Review it, then use --replace to back it up and install this repo version.\n' >&2
  exit 1
else
  mkdir -p "$(dirname "$target")"
  install -m 600 "$source_file" "$target"
  printf 'Installed Herdr config at %s\n' "$target"
fi
