#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Vérifie que tous les rôles s'évaluent, sans rien construire
#   mle check [role...]
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

roles=("$@")
[ $# -gt 0 ] || mapfile -t roles < <(liste_roles)
for role in "${roles[@]}"; do verifie_role "$role"; done

journal=$(mktemp -d)
dossiers_prive+=("$journal")
echecs=0

for role in "${roles[@]}"; do
  # Machine pas encore migrée : évaluée avec l'exemple public
  prive=()
  note="(sans données privées)"
  if [ -e "$sops/prive-$role.yaml" ]; then charge_prive "$role"; note=""; fi

  printf '%-14s ' "$role"
  if nix eval --raw "$flake#nixosConfigurations.$role.config.system.build.toplevel.drvPath" \
       "${prive[@]}" > /dev/null 2> "$journal/$role"; then
    echo "OK $note"
  else
    echo "ERREUR $note"
    echecs=$((echecs + 1))
    # Le vrai message est à la fin, après la trace
    grep -v "^warning:" "$journal/$role" | tac | sed '/error:/q' | tac | sed 's/^ */    /' | head -n 15
  fi
  sed -n 's/^evaluation warning: /    avertissement : /p' "$journal/$role"
done

[ "$echecs" -eq 0 ] || { echo; echo "$echecs rôle(s) en erreur" >&2; exit 1; }
