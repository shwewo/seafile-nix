#!/usr/bin/env bash
# Release steps for .forgejo/workflows/build.yml. Every job attaches its own files to
# one draft release, and the last job publishes it. (upload-artifact doesn't work here:
# Forgejo's artifact links use its public URL, which the m70q runner can't reach.)
#
#   scripts/forgejo-release.sh create <tag>              make the draft, print its id
#   scripts/forgejo-release.sh upload <id> <file>        attach <file> and <file>.sha256,
#                                                        print the checksum line
#   scripts/forgejo-release.sh publish <id> <checksums>  add the notes, publish, tag
#   scripts/forgejo-release.sh discard <id>              delete the draft
#
# Needs: curl, jq, and from the runner GITHUB_API_URL, GITHUB_REPOSITORY, GITHUB_SHA, TOKEN.
set -euo pipefail

releases="$GITHUB_API_URL/repos/$GITHUB_REPOSITORY/releases"

api() { # method url [curl args]
  local method=$1 url=$2
  shift 2
  curl -sS --fail-with-body -X "$method" -H "Authorization: token $TOKEN" "$@" "$url"
}

attach() { # id file
  api POST "$releases/$1/assets?name=$(basename "$2")" -F "attachment=@$2" >/dev/null
}

case "${1:-} $#" in
  "create 2")
    jq -n --arg tag "$2" --arg sha "$GITHUB_SHA" \
      '{tag_name: $tag, target_commitish: $sha, name: "Seafile", draft: true}' |
      api POST "$releases" -H "Content-Type: application/json" -d @- | jq -er .id
    ;;
  "upload 3")
    (cd "$(dirname "$3")" && sha256sum "$(basename "$3")") >"$3.sha256"
    attach "$2" "$3"
    attach "$2" "$3.sha256"
    cat "$3.sha256"
    ;;
  "publish 3")
    # The tag is created now, not with the draft.
    jq -n --arg sums "$3" \
      '{draft: false, body: "## Checksums\n```\n\($sums | rtrimstr("\n"))\n```\n"}' |
      api PATCH "$releases/$2" -H "Content-Type: application/json" -d @- | jq -r .html_url
    ;;
  "discard 2")
    api DELETE "$releases/$2"
    ;;
  *)
    sed -n '2,13p' "$0" >&2
    exit 2
    ;;
esac
