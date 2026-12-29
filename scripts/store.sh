#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Trouve le dossier d'un paquet dans /nix/store
#   mle store <paquet>
#
# Le chemin sort seul sur stdout, le reste sur stderr :
#   ls (mle store firefox)/bin
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

systeme=/run/current-system

aide() {
  cat <<EOF
Trouve le dossier d'un paquet dans /nix/store

Usage : mle store <paquet ou commande>

Cherche dans cet ordre, et s'arrête au premier résultat
  1. Paquets installés
  2. Commandes          mle store rg trouve ripgrep
  3. Dépendances du système
  4. Reste du store     anciennes versions, essais avec nix shell

Exemples
  mle store firefox
  ls (mle store firefox)/bin
EOF
}

dit() { echo "$*" >&2; }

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

# Dossiers seulement : ni .drv, ni archives
reste_store() { find /nix/store -mindepth 1 -maxdepth 1 -type d -name '*-*'; }

# chemin -> "nom chemin", sans la version : comme dans Nix, elle commence
# au premier tiret suivi d'autre chose qu'une lettre
avec_nom() {
  awk '{
    nom = substr($0, length("/nix/store/") + 34)    # 32 caractères de hash et un tiret
    if (match(nom, /-[^a-zA-Z]/)) nom = substr(nom, 1, RSTART - 1)
    print nom, $0
  }'
}

# Garde le nom exact, sans les sorties annexes (documentation, en-têtes...)
nomme() {
  avec_nom | awk -v n="$1" 'tolower($1) == tolower(n) { print $2 }' \
    | { grep -vE -- '-(man|doc|devdoc|info|dev|debug|terminfo)$' || true; } | sort -u
}

commande() {
  local c
  c=$(type -P -- "$1") || return 0
  c=$(readlink -f "$c")
  case "$c" in /nix/store/*) cut -d/ -f1-4 <<< "$c" ;; esac
}

case "${1:-}" in
  ""|-h|--help|help)  aide; exit 0 ;;
  --noms)             installes | avec_nom | cut -d' ' -f1 | sort -u; exit 0 ;;
esac

nom=$1

trouve=$(installes | nomme "$nom")
if [ -n "$trouve" ]; then echo "$trouve"; exit 0; fi

trouve=$(commande "$nom")
if [ -n "$trouve" ]; then dit "Commande fournie par :"; echo "$trouve"; exit 0; fi

trouve=$(dependances | nomme "$nom")
if [ -n "$trouve" ]; then dit "Dépendance du système :"; echo "$trouve"; exit 0; fi

trouve=$(reste_store | nomme "$nom")
if [ -n "$trouve" ]; then dit "Dans le store, mais pas dans le système actif :"; echo "$trouve"; exit 0; fi

dit "Aucun paquet nommé \"$nom\" dans le store"
proches=$(dependances | avec_nom | cut -d' ' -f1 | sort -u | grep -iF -- "$nom" | head -n 15 || true)
[ -z "$proches" ] || dit "Noms proches :"$'\n'"$(sed 's/^/  /' <<< "$proches")"
exit 1
