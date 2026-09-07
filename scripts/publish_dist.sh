#!/usr/bin/env bash
# Publish already-built release bundles to the download bucket.
#
# Why this exists: every route to the shop front used to run through GitHub
# Actions, so when the Actions spending limit was reached, builds that were
# already finished and sitting on disk had no way to reach a customer. This
# is that way. It builds nothing -- it copies what build_linux_releases.sh
# (or a Windows machine) already produced, using the exact object keys the
# site asks for, so a file published from here and a file published by
# .github/workflows/build-linux.yml are indistinguishable.
#
# Credentials come from the environment and are never echoed:
#
#   export R2_ACCOUNT_ID=...        # Cloudflare account id
#   export R2_BUCKET=...            # bucket name
#   export AWS_ACCESS_KEY_ID=...    # R2 API token, Object Read & Write
#   export AWS_SECRET_ACCESS_KEY=...
#   scripts/publish_dist.sh                    # everything in _dist/
#   scripts/publish_dist.sh forex_terminal     # one app, both bundles
#
# Requires the aws CLI (`pip install awscli`), which speaks R2's S3 API.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$ROOT/_dist"
export AWS_DEFAULT_REGION=auto

missing=""
[ -n "${AWS_ACCESS_KEY_ID:-}" ]     || missing="$missing AWS_ACCESS_KEY_ID"
[ -n "${AWS_SECRET_ACCESS_KEY:-}" ] || missing="$missing AWS_SECRET_ACCESS_KEY"
[ -n "${R2_ACCOUNT_ID:-}" ]         || missing="$missing R2_ACCOUNT_ID"
[ -n "${R2_BUCKET:-}" ]             || missing="$missing R2_BUCKET"
if [ -n "$missing" ]; then
  echo "Not publishing:$missing not set." >&2
  echo "See the header of this script for what each one is." >&2
  exit 1
fi

endpoint="https://${R2_ACCOUNT_ID}.r2.cloudflarestorage.com"

# Upload, then read the object back. `aws s3 cp` can exit 0 on a truncated
# PUT, and a half-written bundle is worse than a missing one: it downloads,
# unpacks part-way, and fails on somebody's till.
publish() {
  local file="$1" key="$2" type="$3"
  local size remote
  size="$(stat -c%s "$file")"
  echo "-> $key ($size bytes)"
  aws s3 cp "$file" "s3://${R2_BUCKET}/${key}" \
    --endpoint-url "$endpoint" --content-type "$type" --only-show-errors
  remote="$(aws s3api head-object --bucket "$R2_BUCKET" --key "$key" \
            --endpoint-url "$endpoint" --query ContentLength --output text)"
  if [ "$remote" != "$size" ]; then
    echo "   $key is $remote bytes in the bucket, $size on disk" >&2
    return 1
  fi
  echo "   verified $remote bytes"
}

# Content types match what the bucket already serves. R2 defaults to
# application/octet-stream, which some browsers offer to inspect rather
# than to save.
type_for() {
  case "$1" in
    *.AppImage) echo "application/x-executable" ;;
    *.tar.gz)   echo "application/gzip" ;;
    *.zip)      echo "application/zip" ;;
    *.exe)      echo "application/vnd.microsoft.portable-executable" ;;
    *)          echo "application/octet-stream" ;;
  esac
}

shopt -s nullglob
if [ "$#" -gt 0 ]; then
  files=()
  for app in "$@"; do
    for f in "$DIST/$app-"*; do files+=("$f"); done
  done
  [ "${#files[@]}" -gt 0 ] || { echo "Nothing in $DIST matches: $*" >&2; exit 1; }
else
  files=("$DIST"/*.AppImage "$DIST"/*.tar.gz "$DIST"/*.zip "$DIST"/*.exe)
fi

count=0
for f in "${files[@]}"; do
  [ -f "$f" ] || continue
  key="$(basename "$f")"
  publish "$f" "$key" "$(type_for "$key")"
  count=$((count + 1))
done
echo "published $count file(s) to $R2_BUCKET"
