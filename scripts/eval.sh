#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Affiche une valeur de la config d'une machine
#   mle eval <role> <option>
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

if [ $# -ne 2 ]; then
  cat <<EOF
Affiche une valeur de la config, avec tes données privées

Usage : mle eval <role> <option>

Exemples
  mle eval ex5 networking.hosts
  mle eval ex5 'fileSystems."/".options'
EOF
  exit 0
fi

verifie_role "$1"
charge_prive "$1"
cible="$flake#nixosConfigurations.$1.config.$2"

# JSON lisible si possible, sinon affichage Nix (paquets, fonctions...)
if json=$(nix eval --json "$cible" "${prive[@]}" 2>/dev/null); then
  nix shell nixpkgs#jq -c jq . <<< "$json"
else
  nix eval "$cible" "${prive[@]}"
fi
