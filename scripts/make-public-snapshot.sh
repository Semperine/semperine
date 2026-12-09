#!/bin/zsh
# Licensed under GPL-3.0. See LICENSE.
#
# Makes a history-free public snapshot of Semperine's source.
#
#   scripts/make-public-snapshot.sh <empty-folder> [commit]
#
# Exports the tracked files at <commit> (default HEAD) into <empty-folder>, leaves out the
# private notes, scans what is left for the owner's details, and makes one commit there under
# a neutral name. It pushes nothing: the owner adds the public repository as a remote and pushes.
#
# This repository's history carries author emails and session links on many commits, so it
# stays private; only snapshots go public. Run it again for each public update: each run is a
# fresh folder and one commit, or point it at a clone of the public repository's working tree
# after emptying it (everything but .git).

set -euo pipefail

dest=${1:?usage: scripts/make-public-snapshot.sh <empty-folder> [commit]}
rev=${2:-HEAD}
repo=$(git -C "$(dirname "$0")/.." rev-parse --show-toplevel)

# Private to the owner: notes for Claude, Apple requests with his account details, a debug log,
# the workflow that publishes from the private repository, and Nook's release workflow (releases
# of the public repository come from that publishing workflow, and a v* tag would start it there).
excluded=(
  CLAUDE.md
  docs/default-browser-request.md
  docs/app-store-connect.md
  docs/apple-browser-list-pr.md
  docs/bundle-id-move.md
  Semperine/Utils/Debug/NavigationRootCauseAnalysis.md
  .github/workflows/publish-public.yml
  .github/workflows/macos-notarize.yml
)

mkdir -p "$dest"
if [[ -n "$(ls -A "$dest" | grep -v '^\.git$' || true)" ]]; then
  echo "error: $dest is not empty (only a .git folder may be there)" >&2
  exit 1
fi

sha=$(git -C "$repo" rev-parse --short "$rev")
git -C "$repo" archive --format=tar "$rev" | tar -x -C "$dest"
for file in $excluded; do rm -f "$dest/$file"; done

# Anything that would link the snapshot to the owner. The apps' id is app.semperine.browser; the
# earlier id stays only where the Mac reads its old container once (LegacyDataMigration and the
# Mac's entitlements), until no installed copy is that old.
# The owner's email, git name and home folder are read from this Mac, never written here. In
# GitHub Actions they come from the SNAPSHOT_FORBIDDEN secret, one value to a line.
patterns=(
  'claude\.ai/code'
  'Claude-Session[:]'
)
literals=("$HOME")
for value in "$(git -C "$repo" config user.email || true)" "$(git -C "$repo" config user.name || true)" \
  ${(f)${SNAPSHOT_FORBIDDEN:-}}; do
  [[ -n "$value" ]] && literals+=("$value")
done
found=0
report() {
  echo "error: $1 appears in:" >&2
  echo "$2" | sed "s|^$dest/|  |" >&2
  found=1
}
# grep: 0 found, 1 not found, anything else is a failed check and stops the snapshot.
search() {
  local hits code=0
  hits=$(grep -rIl --exclude-dir=.git "$@" "$dest") || code=$?
  (( code > 1 )) && { echo "error: the search failed" >&2; exit 1; }
  print -r -- "$hits"
}
for pattern in $patterns; do
  hits=$(search -E -e "$pattern")
  [[ -n "$hits" ]] && report "'$pattern'" "$hits"
done
for value in $literals; do
  # The value itself is not printed, so a secret one stays out of the log.
  hits=$(search -i -F -e "$value")
  [[ -n "$hits" ]] && report "a forbidden value" "$hits"
done
(( found )) && { echo "Nothing committed. Remove those lines, commit here, and run again." >&2; exit 1; }

echo "Kept for the one-time move from the earlier id:"
grep -rIl 'aaronrolston' "$dest" --exclude-dir=.git | sed "s|^$dest/|  |" || true

[[ -d "$dest/.git" ]] || git -C "$dest" init -q -b main
git -C "$dest" add -A
if git -C "$dest" rev-parse -q --verify HEAD >/dev/null && git -C "$dest" diff --cached --quiet; then
  echo "Nothing changed since the last snapshot; nothing committed."
  exit 0
fi
git -C "$dest" \
  -c user.name="Semperine" -c user.email="noreply@semperine.app" \
  -c commit.gpgsign=false \
  commit -q -m "Semperine source at $sha"
echo "Snapshot of $sha committed in $dest as one commit by \"Semperine\"."
echo "Next: git -C $dest remote add origin <public-repo-url> && git -C $dest push -u origin main"
