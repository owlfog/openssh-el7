#!/usr/bin/env bash
set -euo pipefail

mkdir -p build/cache
while read -r hash file; do
  case "$file" in
    openssh-*) url="https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/$file" ;;
    openssl-*) url="https://github.com/openssl/openssl/releases/download/${file%.tar.gz}/$file" ;;
    *) exit 1 ;;
  esac
  path="build/cache/$file"
  if [[ ! -f "$path" ]]; then
    curl -fsSL --retry 3 "$url" -o "$path.tmp"
    echo "$hash  $path.tmp" | sha256sum -c -
    mv "$path.tmp" "$path"
  fi
done < packaging/SHA256SUMS
(cd build/cache && sha256sum -c ../../packaging/SHA256SUMS)
