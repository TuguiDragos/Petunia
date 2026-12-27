#!/bin/bash
# release.sh <report.json>
# Can people get Petunia, and does the Petunia they have find the new one? It compares the latest release with what Petunia reads once a
# day to find an update, and with Homebrew. It never downloads Petunia itself, so the number of downloads stays true.
set -euo pipefail

report=$1 repo=${GITHUB_REPOSITORY:-TuguiDragos/Petunia} tap=TuguiDragos/homebrew-tap
feed=$(tr -d '\n' < "$(dirname "$0")/../../Info.plist" | sed 's/.*<key>SUFeedURL<\/key>[^<]*<string>\([^<]*\)<.*/\1/')

write() {   # write <level> <title> <text>
  jq -n --arg level "$1" --arg title "$2" --arg text "$3" '$ARGS.named' > "$report"
  echo "$2"; exit
}
blind() { write unreachable "The weekly check cannot see the release of Petunia" "GitHub did not answer, so the check could not look at the latest release. This says nothing about Petunia.

## What to do

Wait for the next check. When GitHub answers again, this issue closes by itself."; }

latest=$(gh api "repos/$repo/releases/latest") || blind
cask=$(gh api "repos/$tap/contents/Casks/petunia.rb" --jq .content | base64 -d) || blind
found=$(mktemp)
answer=$(curl -sL --retry 3 -o "$found" -w '%{http_code}' "$feed") || blind
case $answer in 200 | 404) ;; *) blind ;; esac

version=$(jq -r '.tag_name | ltrimstr("v")' <<< "$latest")
first() { grep -oE "$1" "$found" | head -1 || true; }
offered=$(first '<sparkle:shortVersionString>[^<]*' | cut -d'>' -f2)
address=$(first 'enclosure url="[^"]*' | cut -d'"' -f2)
length=$(first ' length="[0-9]*' | tr -dc 0-9)
size=$(jq -r --arg url "$address" '.assets[] | select(.browser_download_url == $url and .state == "uploaded") | .size' <<< "$latest")
brewed=$(sed -n 's/^ *version "\(.*\)"/\1/p' <<< "$cask") sum=$(sed -n 's/^ *sha256 "\(.*\)"/\1/p' <<< "$cask")
zip=$(jq -r --arg name "Petunia-$version.zip" '.assets[] | select(.name == $name) | .digest | ltrimstr("sha256:")' <<< "$latest")

updates="" brew="" fix=()
if [ "$answer" = 404 ]; then
  updates="Petunia finds nothing when it looks for a new version."
  fix+=("Put the \`appcast.xml\` made by \`Release/release.sh\` in the release $version.")
elif ! grep -q sparkle-signatures "$found" || [ -z "$(first 'edSignature="[^"]')" ]; then
  updates="Petunia refuses the update, because it is not signed."
  fix+=("Make the release again with \`Release/release.sh\`, which signs it, and put its \`appcast.xml\` in the release $version.")
elif [ "$offered" != "$version" ]; then
  updates="Petunia offers version $offered, and the latest one is $version."
  fix+=("Put the \`appcast.xml\` that \`Release/release.sh\` made for $version in its release.")
elif [ -z "$size" ]; then
  updates="Petunia finds version $version and cannot download it."
  fix+=("Put this file in the release: \`$address\`.")
elif [ "$size" != "$length" ]; then
  updates="Petunia refuses version $version, because its file is not the one that was signed."
  fix+=("Put the disk image and the \`appcast.xml\` from the same run of \`Release/release.sh\` in the release $version.")
fi
if [ "$brewed" != "$version" ]; then
  brew="it installs version $brewed, and the latest one is $version."
  fix+=("Write $version and the SHA-256 of its zip in \`Casks/petunia.rb\`, in the repository [homebrew-tap](https://github.com/$tap).")
elif [ "$sum" != "$zip" ]; then
  brew="it refuses to install, because the file is not the one it expects."
  fix+=("Write the SHA-256 of \`Petunia-$version.zip\` in \`Casks/petunia.rb\`, in the repository [homebrew-tap](https://github.com/$tap): \`${zip:-the zip is missing from the release}\`.")
fi

if [ -z "$updates$brew" ]; then write fine "People can get Petunia $version" "The update and Homebrew both have the latest version."; fi

notes=() works="People can still download Petunia by hand from the [latest release](https://github.com/$repo/releases/latest)."
if [ -n "$updates" ]; then notes+=("- **Updates**: $updates") what=Updates; else works="The Petunia that people have finds version $version."; fi
if [ -n "$brew" ]; then notes+=("- **Homebrew**: $brew") what="${updates:+Updates and }Homebrew"; else works="Homebrew installs version $version."; fi
fix+=("Run the check again. When everybody can get it, this issue closes by itself.")
write broken "Petunia needs a fix: $what" "The latest release is $version, and not everybody can get it.

## What people notice

$(printf '%s\n' "${notes[@]}")

## What to do

$(printf '%s\n' "${fix[@]}" | awk '{ print NR ". " $0 }')

## What still works

$works"
