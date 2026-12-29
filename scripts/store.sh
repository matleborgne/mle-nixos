#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Trouve les entrées de /nix/store qui correspondent à un motif
#   mle store <motif>
#
# Les chemins sortent sur stdout, les titres sur stderr
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

systeme=/run/current-system

aide() {
  cat <<EOF
Trouve toutes les entrées de /nix/store qui correspondent à un motif

Usage : mle store <motif>

Le motif est cherché dans le nom et la version, sans tenir compte des
majuscules. C'est une expression régulière : ^ début du nom, $ fin

Exemples
  mle store firefox            Tout ce qui contient firefox
  mle store '^firefox-[0-9]'   Firefox seulement, toutes versions
  mle store rg                 Aussi le paquet qui fournit la commande rg

Les .drv (recettes de construction) ne sont pas affichés
EOF
}

# Paquets installés, ceux du système et ceux de l'utilisateur
installes() {
  local p r
  for p in "$systeme/sw" "/etc/profiles/per-user/${USER:-$(id -un)}" "$HOME/.nix-profile"; do
    [ -e "$p" ] || continue
    while read -r r; do
      case "$r" in
        *-home-manager-path) nix-store -q --references "$r" ;;   # paquets de home-manager
        *)                   echo "$r" ;;
      esac
    done < <(nix-store -q --references "$(readlink -f "$p")")
  done | sort -u
}

dependances() { nix-store -qR "$systeme"; }

tout_store() { find /nix/store -mindepth 1 -maxdepth 1 -name '*-*' ! -name '*.drv' ! -name '*.lock' ! -name '.*'; }

# Garde les chemins dont le nom correspond au motif, triés par nom
# Le nom commence au 45e caractère, après /nix/store/<hash>-
filtre() {
  MOTIF=$1 awk '
    BEGIN { m = tolower(ENVIRON["MOTIF"]) }
    { nom = tolower(substr($0, 45)); if (nom ~ m) print nom "\t" $0 }' | sort -V | cut -f2
}

commande() {
  local c
  c=$(type -P -- "$1") || return 0
  c=$(readlink -f "$c")
  case "$c" in /nix/store/*) cut -d/ -f1-4 <<< "$c" ;; esac
}

# groupe <titre> <liste> : affiche ce qui est dans la liste et pas encore affiché
reste=""
groupe() {
  local trouve
  trouve=$(grep -Fx -f <(echo "$2") <<< "$reste" || true)
  [ -n "$trouve" ] || return 0
  echo "── $1" >&2
  echo "$trouve"
  reste=$(grep -vFx -f <(echo "$trouve") <<< "$reste" || true)
}

case "${1:-}" in
  ""|-h|--help|help)  aide; exit 0 ;;
  --noms)             installes | cut -c45- | sed 's/-[^a-zA-Z].*//' | sort -u; exit 0 ;;
esac

motif=$1
cmd=$(commande "$motif")
reste=$(tout_store | filtre "$motif") || stop "motif invalide : $motif"
if [ -n "$cmd" ] && ! grep -qFx -- "$cmd" <<< "$reste"; then reste=$cmd$'\n'$reste; fi
[ -n "$reste" ] || stop "aucune entrée ne correspond à \"$motif\" dans /nix/store"

[ -z "$cmd" ] || groupe "Fournit la commande $motif" "$cmd"
groupe "Installé" "$(installes)"
groupe "Dépendance du système actif" "$(dependances)"
if [ -n "$reste" ]; then
  echo "── Hors du système actif (anciennes versions, essais...)" >&2
  echo "$reste"
fi
