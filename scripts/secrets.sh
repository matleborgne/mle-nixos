#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Gère les fichiers chiffrés de sops/
#   mle secrets <list|edit|keys|push|pull>
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

aide() {
  cat <<EOF
Gère les fichiers chiffrés de $sops

Usage : mle secrets <action>

Actions
  list             Fichiers, et qui peut les ouvrir
  edit <fichier>   Déchiffre, ouvre l'éditeur, puis rechiffre
  keys [fichier]   Applique .sops.yaml après l'ajout ou le retrait d'une clé
  push [adresse]   Envoie vers la sauvegarde
  pull [adresse]   Récupère depuis la sauvegarde

Sans adresse, push et pull lisent "sauvegarde_sops" dans prive-$(role_local).yaml
ou dans un fichier qu'il inclut :
  sauvegarde_sops: "machine:/dossier/distant"
EOF
}

# sops installé, ou téléchargé le temps de la commande
sops_cmd() {
  if command -v sops > /dev/null; then sops "$@"
  else nix shell nixpkgs#sops -c sops "$@"
  fi
}

chiffre() { sops_cmd filestatus "$1" 2>/dev/null | grep -q '"encrypted":true'; }

noms_fichiers() {
  local f
  for f in "$sops"/*.yaml; do [ ! -e "$f" ] || basename "$f" .yaml; done
}

# ex5 -> prive-ex5 si ex5.yaml n'existe pas
trouve_fichier() {
  local nom="${1%.yaml}"
  case "$nom" in ""|*[!a-zA-Z0-9_.-]*) stop "nom de fichier invalide : $1" ;; esac
  if [ ! -e "$sops/$nom.yaml" ] && [ -e "$sops/prive-$nom.yaml" ]; then nom="prive-$nom"; fi
  echo "$nom"
}

# Clé publique -> nom donné dans .sops.yaml ("- &ex5 age1...")
nom_cle() {
  local nom=""
  if [ -e "$sops/.sops.yaml" ]; then
    nom=$(awk -v c="$1" '{ for (i = 2; i <= NF; i++) if ($i == c && $(i-1) ~ /^&/) { print substr($(i-1), 2); exit } }' "$sops/.sops.yaml")
  fi
  echo "${nom:-inconnue(${1:0:12}…)}"
}

liste() {
  local nom f qui type cle
  # Titres sans accent : printf les compterait en double
  printf '%-24s %-10s %s\n' "FICHIER" "CONTENU" "PEUT L'OUVRIR"
  for nom in $(noms_fichiers); do
    f="$sops/$nom.yaml"
    type="secrets"
    case "$nom" in prive-*) type="config" ;; esac
    if chiffre "$f"; then
      qui=""
      while read -r cle; do qui+="${qui:+, }$(nom_cle "$cle")"; done \
        < <(sed -n 's/.*recipient: *//p' "$f" | tr -d '"')
    else
      qui="! PAS CHIFFRÉ : tout le monde"
    fi
    printf '%-24s %-10s %s\n' "$nom" "$type" "$qui"
  done
  cat <<EOF

secrets : déposés dans /run/secrets, jamais dans /nix/store
config  : lus par Nix au rebuild, finissent lisibles dans /nix/store
EOF
}

edite() {
  local nom f reponse
  [ $# -eq 1 ] || stop "indique un fichier : $(noms_fichiers | tr '\n' ' ')"
  nom=$(trouve_fichier "$1")
  f="$sops/$nom.yaml"

  if [ ! -e "$f" ]; then
    read -rp "$nom.yaml n'existe pas. Le créer ? (o/N) " reponse
    [ "$reponse" = o ] || exit 1
  fi
  echo "Fichier : $f"

  # sops cherche .sops.yaml à partir du dossier courant
  # Code 200 : fermé sans modification
  local code=0
  ( cd "$sops" && EDITOR="${EDITOR:-nano}" sops_cmd "$nom.yaml" ) || code=$?
  [ "$code" -eq 0 ] || [ "$code" -eq 200 ] || exit "$code"
  [ -e "$f" ] || exit 0

  case "$nom" in prive-*)
    if ( cd "$sops" && sops_cmd decrypt "$nom.yaml" ) | grep -E "PRIVATE KEY-----|AGE-SECRET-KEY" > /dev/null; then
      echo "ATTENTION : $nom.yaml contient une clé privée." >&2
      echo "Ces données finissent lisibles dans /nix/store : déplace-la dans un fichier de secrets." >&2
      exit 1
    fi ;;
  esac
  [ "$code" -eq 200 ] || echo "Modifié. Pense à : mle secrets push, puis mle rebuild"
}

cles() {
  local nom
  [ -e "$sops/.sops.yaml" ] || stop "$sops/.sops.yaml introuvable"
  if [ $# -gt 0 ]; then nom=$(trouve_fichier "$1"); set -- "$nom"
  else mapfile -t fichiers < <(noms_fichiers); set -- "${fichiers[@]}"
  fi
  for nom in "$@"; do
    [ -e "$sops/$nom.yaml" ] || stop "$nom.yaml introuvable"
    chiffre "$sops/$nom.yaml" || { echo "$nom : pas chiffré, ignoré" >&2; continue; }
    # Montre les clés ajoutées et retirées, et demande confirmation
    ( cd "$sops" && sops_cmd updatekeys "$nom.yaml" )
  done
}

adresse_sauvegarde() {
  local a
  charge_prive "$(role_local)"
  a=$(nix shell nixpkgs#jq -c jq -rs 'map(.sauvegarde_sops // empty) | last // empty' "${prive[2]#path:}"/*.json)
  [ -n "$a" ] || stop "aucune adresse : ajoute sauvegarde_sops dans prive-$(role_local).yaml, ou donne-la en argument"
  adresse=$a
}

synchronise() {
  local sens=$1 adresse=${2:-}
  command -v "sops-$sens" > /dev/null || stop "sops-$sens introuvable : active mle.apps.sops-sync"
  [ -n "$adresse" ] || adresse_sauvegarde
  case "$sens" in
    push) sops-push -from "$sops" -to "$adresse" ;;
    pull) sops-pull -from "$adresse" -to "$sops" ;;
  esac
}

case "${1:-}" in ""|-h|--help|help) aide; exit 0 ;; esac

action=$1
shift
case "$action" in
  list)            liste ;;
  edit)            edite "$@" ;;
  keys)            cles "$@" ;;
  push|pull)       synchronise "$action" "$@" ;;
  --fichiers)      noms_fichiers ;;
  *)               aide >&2; exit 1 ;;
esac
