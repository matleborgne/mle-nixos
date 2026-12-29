#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Ouvre une session Nix dans la config d'une machine
#   mle repl [role]
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

role=${1:-$(role_local)}
verifie_role "$role"
charge_prive "$role"

cat <<EOF
Config de $role, avec tes données privées. Rien n'est modifié.
  config.<option>    valeur finale          config.fileSystems."/".options
  options.<option>   d'où elle vient        options.networking.hostName.files
  pkgs, lib          pour tester du code    lib.concatMap (x: [ x x ]) [ 1 2 ]
  :q                 quitter
EOF

nix repl "$flake#nixosConfigurations.$role" "${prive[@]}"
