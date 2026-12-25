#!/bin/bash
# issue.sh build <success|failure>
# issue.sh <catalog|play> <report.json>
# Keeps one issue for each kind of check: opens it, updates it when the result changes, and closes it when all is well.
set -euo pipefail

kind=$1 result=$2
repo=${GITHUB_REPOSITORY:-TuguiDragos/Petunia}
mark="<!-- petunia weekly check: $kind -->"

if [ "$kind" = build ]; then
  level=broken
  if [ "$result" = success ]; then level=fine; fi
  title="Petunia needs a fix: it no longer builds"
  text=$(cat <<'TEXT'
A new version of macOS or of the Apple tools has changed something, and Petunia no longer builds or one of its tests fails.

## What you will notice

Nothing, in the Petunia you already have. A new version cannot be made until this is fixed.

## What to do

1. Open the run below, and look for the first line in red.
2. Fix it, and run the check again. When everything works, this issue closes by itself.
TEXT
)
else
  level=$(jq -r .level "$result")
  title=$(jq -r .title "$result")
  text=$(jq -r .text "$result")
fi
[ -n "${RUN:-}" ] && text="$text"$'\n\n'"<sub>[See the run of the check]($RUN)</sub>"

# It looks only at issues with one of its own labels. Strangers cannot add labels, so they cannot trick it into changing an issue.
find_issue() {   # find_issue <mark>
  gh issue list --repo "$repo" --state open --limit 200 --json number,body,labels |
    jq -r --arg mark "$1" '[.[] | select((.body | startswith($mark)) and (.labels | map(.name) | any(. == "needs a fix" or . == "get ready"))) | .number][0] // empty'
}
open=$(find_issue "$mark")

case $level in
  fine)
    if [ -z "$open" ]; then echo "all is well"; exit; fi
    gh issue close "$open" --repo "$repo" --comment "Everything works again, so I am closing this issue." > /dev/null
    echo "closed $open"
    exit ;;
  unreachable) echo "::warning::$title. This says nothing about Petunia."; exit ;;
  broken) label="needs a fix" other="get ready" color=B3261E about="Something in Petunia no longer works" ;;
  changed) label="get ready" other="needs a fix" color=0B5CAD about="YouTube Music is changing, and Petunia still works" ;;
  *) echo "unknown result: $level" >&2; exit 1 ;;
esac

gh label create "$label" --repo "$repo" --color "$color" --description "$about" > /dev/null 2>&1 || true
file=$(mktemp)
printf '%s\n\n%s\n' "$mark" "$text" > "$file"

if [ -z "$open" ]; then
  gh issue create --repo "$repo" --title "$title" --body-file "$file" --label "$label"
elif [ "$(gh issue view "$open" --repo "$repo" --json title --jq .title)" = "$title" ]; then
  gh issue edit "$open" --repo "$repo" --body-file "$file" > /dev/null
  echo "still open: $open"
else
  gh issue edit "$open" --repo "$repo" --title "$title" --body-file "$file" --add-label "$label" --remove-label "$other" > /dev/null
  gh issue comment "$open" --repo "$repo" --body "The result has changed since the last check, so I have updated this issue." > /dev/null
  echo "updated: $open"
fi
