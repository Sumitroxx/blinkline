#!/bin/zsh
# Prints the notes of one version from CHANGELOG.md, for its GitHub release. Fails if there are none.
#   zsh release-notes.sh 0.4.0
DIR=${0:A:h}; V=${1:-$(source $DIR/app.conf; print -r -- $VERSION)}
OUT=$(awk -v v="$V" '/^## /{on = ($2 == v); next} on' $DIR/CHANGELOG.md)
[[ $OUT == *[a-z]* ]] || { echo "CHANGELOG.md has no notes for $V. Write them first." >&2; exit 1; }
print -r -- "${OUT##$'\n'}"
