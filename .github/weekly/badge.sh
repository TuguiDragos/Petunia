#!/bin/bash
# badge.sh <report.json> [show]
# Writes the first badge of the README: does Petunia work, and when was that checked? It is a small file on main, which shields.io draws.
# With "show" it only prints it.
set -euo pipefail

report=$1 repo=${GITHUB_REPOSITORY:-TuguiDragos/Petunia} path=.github/weekly/badge.json
case $(jq -r .level "$report") in
  unreachable) echo "it could not look, so the last date stays"; exit ;;
  broken) broken=true ;;
  # The two halves of the check run on different computers, so it asks for the issues of both. Strangers cannot add labels.
  *) broken=$(gh issue list --repo "$repo" --state open --label "needs a fix" --limit 200 --json body \
       --jq 'any(.[].body; startswith("<!-- petunia weekly check: catalog -->") or startswith("<!-- petunia weekly check: play -->"))') ;;
esac
if [ "$broken" = true ]; then
  word="Needs a fix" color=FF9B8F line="M12 7.5v5.5M12 16.4v.1"
else
  word=Works color=9BD89B line="m8 12.4 2.8 2.8 5.4-6"
fi
icon="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none' stroke='#$color' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round'><circle cx='12' cy='12' r='8.8'/><path d='$line'/></svg>"

new=$(jq -n --arg word "$word" --arg day "Checked $(LC_ALL=C date '+%B %-d, %Y')" --arg icon "$icon" \
  '{schemaVersion: 1, label: $word, message: $day, labelColor: "201F1D", color: "3A3733", logoSvg: $icon}')
if [ "${2:-}" = show ]; then echo "$new"; exit; fi

says=$(jq -r '.label + ". " + .message' <<< "$new")
old=$(gh api "repos/$repo/contents/$path?ref=main" 2> /dev/null) || old='{}'   # not there yet
if [ "$(jq -r '.content // ""' <<< "$old" | base64 -d)" = "$new" ]; then echo "the badge says it already: $says"; exit; fi
jq -n --arg message "$says"$'\n\n'"Co-authored-by: Țugui Dragoș <106971487+TuguiDragos@users.noreply.github.com>" --arg content "$(base64 <<< "$new" | tr -d '\n')" \
  --argjson old "$old" '{branch: "main", message: $message, content: $content} + ($old | {sha} | with_entries(select(.value)))' |
  gh api -X PUT "repos/$repo/contents/$path" --input - > /dev/null
echo "the badge says: $says"
