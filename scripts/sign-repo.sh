#!/usr/bin/env bash
set -euo pipefail

: "${RPM_GPG_NAME:?Set RPM_GPG_NAME to the GPG key identity used for repo signing}"

GNUPGHOME="$(mktemp -d)"
export GNUPGHOME
REPO_DIR="${REPO_DIR:-dist/repo/el7/x86_64}"
PUBLIC_KEY_OUT="${RPM_GPG_PUBLIC_KEY_OUT:-dist/RPM-GPG-KEY-rosa-khutor}"
REPOMD="$REPO_DIR/repodata/repomd.xml"

mkdir -p dist
if [[ -n "${RPM_GPG_PRIVATE_KEY_B64:-}" ]]; then
  printf '%s' "$RPM_GPG_PRIVATE_KEY_B64" | base64 -d | gpg --batch --import
else
  gpg --batch --import "${RPM_GPG_PRIVATE_KEY_FILE:?Missing signing key}"
fi
gpg --batch --list-secret-keys "$RPM_GPG_NAME" >/dev/null

if [[ ! -f "$REPOMD" ]]; then
  echo "Repo metadata not found: $REPOMD" >&2
  exit 1
fi

# --passphrase-fd bypasses pinentry in headless Docker (same path as rpmsign's %__gpg_sign_cmd).
gpg --batch --yes --armor --detach-sign \
  --digest-algo SHA256 \
  --passphrase-fd 3 \
  --local-user "$RPM_GPG_NAME" \
  "$REPOMD" 3< <(printf '%s' "${RPM_GPG_PASSPHRASE:-}")

gpg --batch --armor --export "$RPM_GPG_NAME" | cmp - "$PUBLIC_KEY_OUT"
gpg --batch --verify "$REPOMD.asc" "$REPOMD"

echo "Repo metadata signature: $PWD/$REPOMD.asc"
echo "RPM public key: $PWD/$PUBLIC_KEY_OUT"
