#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Montre ce qu'un rebuild changerait, sans rien installer
#   mle diff [role]
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

source "$( dirname -- "${BASH_SOURCE[0]}" )/lib/prive.sh"

role=${1:-$(role_local)}
verifie_role "$role"
[ "$role" = "$(role_local)" ] \
  || echo "Attention : comparaison de $role avec cette machine ($(role_local))" >&2
charge_prive "$role"

actuel=/run/current-system
config="$flake#nixosConfigurations.$role.config"
nouveau=$(nix build "$config.system.build.toplevel" --no-link --print-out-paths "${prive[@]}")

if [ "$(readlink -f $actuel)" = "$nouveau" ]; then
  echo "Aucun changement : ce système est déjà installé"
  exit 0
fi

titre() { echo; echo "── $1"; }

titre "Paquets"
paquets=$(nix store diff-closures "$actuel" "$nouveau")
echo "${paquets:-aucune différence de version}"

# Fichiers qui peuvent empêcher la machine de démarrer
for f in etc/fstab etc/crypttab kernel-params; do
  titre "$f"
  changement=$(diff -U0 <(cat "$actuel/$f" 2>/dev/null) <(cat "$nouveau/$f" 2>/dev/null) \
    | grep -v '^\(---\|+++\|@@\)' || true)
  echo "${changement:-identique}"
done

titre "Disques"
luks=$(nix eval --quiet --quiet --quiet --raw "$config.boot.initrd.luks.devices" "${prive[@]}" \
  --apply 'd: builtins.concatStringsSep "\n" (map (x: x.device) (builtins.attrValues d))')
absents=0
while read -r disque suite; do
  case "$disque" in /dev/disk/*) ;; *) continue ;; esac
  [ -e "$disque" ] && continue
  case "$suite" in
    *nofail*) echo "absent, mais facultatif : $disque" ;;
    *)        echo "ABSENT DE CETTE MACHINE : $disque"; absents=$((absents + 1)) ;;
  esac
done < <(cat "$nouveau/etc/fstab"; echo "$luks")
if [ "$absents" -gt 0 ]; then
  echo "N'installe pas : la machine pourrait ne plus démarrer"
else
  echo "tous les disques nécessaires sont présents"
fi

titre "Après l'installation"
if [ "$(readlink -f /run/booted-system/kernel)" != "$(readlink -f "$nouveau/kernel")" ] \
   || [ "$(readlink -f /run/booted-system/systemd)" != "$(readlink -f "$nouveau/systemd")" ]; then
  echo "noyau ou systemd différent : préfère « mle rebuild $role boot », puis redémarre"
else
  echo "« mle rebuild $role » suffit"
fi
[ "$absents" -eq 0 ]
