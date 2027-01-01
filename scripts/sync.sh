#!/usr/bin/env bash

PATH=$PATH:/run/current-system/sw/bin
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Autosync last github modifications to modules
#   mle sync
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

current=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
cd "$current"/../../github

# Récupère GitHub, puis liste les commits reçus
avant=$(git rev-parse HEAD)
git pull -q origin main
commits=$(git log --format='  %h %s' "$avant"..HEAD)

# Copie vers build. --delete n'agit que dans les dossiers cités : secrets/ et
# sops/ ne sont pas touchés. -c compare le contenu, pas les dates
# Pas de flake.lock : celui de build est indépendant de GitHub
sortie=$(rsync -acx --delete --out-format='%i %n' \
  modules pkgs roles scripts prive repos base.nix flake.nix ../build/)

# Codes de rsync : *deleting supprimé, >f+++ nouveau, >f modifié
# Le reste (dossiers, dates, droits) n'est pas affiché
fichiers=$(awk '
  { code = $1; nom = $0; sub(/^[^ ]+ +/, "", nom) }
  code == "*deleting"   { if (nom !~ /\/$/) print "  - " nom; next }
  code ~ /^>f\+/        { print "  + " nom; next }
  code ~ /^>f/          { print "  ~ " nom }
' <<< "$sortie" | sort -k2)

if [ -n "$commits" ]; then
  echo "Commits reçus"
  echo "$commits"
fi

if [ -n "$fichiers" ]; then
  echo "Fichiers mis à jour ( + nouveau, ~ modifié, - supprimé )"
  echo "$fichiers"
else
  echo "Déjà à jour"
fi
