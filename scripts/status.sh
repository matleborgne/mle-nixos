#!/usr/bin/env bash
set -euo pipefail

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# État de cette machine, et ce qui demande une action
#   mle status
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
#
# Ne modifie rien, ne demande pas de mot de passe
# ✓ rien à faire    ! à regarder    · information

flake=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )/.." && pwd )
github=${MLE_GITHUB:-$flake/../github}

installe=/run/current-system            # config active
demarre=/run/booted-system              # config au dernier démarrage
prochain=/nix/var/nix/profiles/system   # config au prochain démarrage

actions=0
titre() { echo; echo "── $1"; }
info()  { printf '  · %-10s %s\n' "$1" "$2"; }
bon()   { printf '  ✓ %s\n' "$1"; }
agir()  { printf '  ! %s\n' "$1"; actions=$((actions + 1)); }

jours() { echo $(( ($(date +%s) - $1) / 86400 )); }
meme()  { [ "$(readlink -f "$1" 2>/dev/null)" = "$(readlink -f "$2" 2>/dev/null)" ]; }


titre "Système"
info "Machine"  "$(cat /proc/sys/kernel/hostname)"
info "NixOS"    "$(cat $installe/nixos-version 2>/dev/null || echo inconnu)"
info "Noyau"    "$(uname -r)"
info "Allumage" "il y a $(jours "$(awk '/^btime/ { print $2 }' /proc/stat)") jour(s)"
info "Config"   "activée le $(date -d "@$(stat -c %Y $installe)" '+%d/%m/%Y à %H:%M')"


titre "Redémarrage"
raisons=()
if ! meme $prochain $installe; then
  raisons+=("la version active n'est pas celle du prochain démarrage")
fi
if ! meme $demarre/kernel $installe/kernel || ! meme $demarre/kernel-modules $installe/kernel-modules; then
  raisons+=("le noyau a changé")
fi
if ! meme $demarre/systemd $installe/systemd; then
  raisons+=("systemd a changé")
fi
# "switch" ne relance pas l'écran de connexion : l'ancien reste en mémoire
dm=etc/systemd/system/display-manager.service
if [ -e $installe/$dm ] && [ -e $demarre/$dm ] && ! cmp -s $demarre/$dm $installe/$dm; then
  lance=$(systemctl show --timestamp=unix -p ExecMainStartTimestamp --value display-manager 2>/dev/null || true)
  if [ -n "$lance" ] && [ "${lance#@}" -lt "$(stat -c %Y $installe)" ]; then
    raisons+=("l'écran de connexion tourne encore dans son ancienne version")
  fi
fi
if [ "${#raisons[@]}" -eq 0 ]; then
  bon "pas nécessaire"
else
  for r in "${raisons[@]}"; do agir "$r"; done
fi


titre "Services en échec"
echecs=0
while read -r unite _; do
  [ -n "$unite" ] || continue
  agir "$unite    systemctl status $unite"; echecs=1
done < <(systemctl list-units --failed --plain --no-legend 2>/dev/null || true)
while read -r unite _; do
  [ -n "$unite" ] || continue
  agir "$unite    systemctl --user status $unite"; echecs=1
done < <(systemctl --user list-units --failed --plain --no-legend 2>/dev/null || true)
[ $echecs -eq 1 ] || bon "aucun"


titre "Disques"
pleins=0
while read -r _ pourcent libre cible; do
  [ "${pourcent%\%}" -ge 90 ] 2>/dev/null || continue
  agir "$cible plein à $pourcent, reste $libre"; pleins=1
done < <(df -h --local --output=source,pcent,avail,target -x tmpfs -x devtmpfs -x efivarfs -x overlay 2>/dev/null \
           | tail -n +2 | awk '!vu[$1]++')
[ $pleins -eq 1 ] || bon "aucun disque rempli à plus de 90 %"


titre "Configuration"
if [ -d "$github/.git" ]; then
  # Lecture seule : compare sans rien télécharger dans le dépôt
  local_=$(git -C "$github" rev-parse HEAD 2>/dev/null || true)
  distant=$(GIT_TERMINAL_PROMPT=0 timeout 8 git -C "$github" ls-remote origin refs/heads/main 2>/dev/null | cut -f1 || true)
  if [ -z "$distant" ]; then info "GitHub" "injoignable, non vérifié"
  elif [ "$local_" = "$distant" ]; then bon "à jour avec GitHub"
  else agir "GitHub a des changements    mle sync"
  fi

  # Fichiers modifiés dans build, que le prochain sync effacerait
  if [ "$local_" = "$distant" ]; then
    modifies=$(for x in modules pkgs roles scripts prive base.nix flake.nix; do
        [ -e "$github/$x" ] || continue
        rsync -rcn --delete --out-format=%n "$github/$x" "$flake/" 2>/dev/null | grep -v '/$' || true
      done | sed 's/^deleting //')
    if [ -n "$modifies" ]; then
      agir "différents de GitHub, le prochain « mle sync » les écrasera :"
      while read -r f; do echo "      $f"; done <<< "$modifies"
    fi
  fi
fi
if [ -e "$flake/flake.lock" ]; then
  if [ -e "$github/flake.lock" ] && ! cmp -s "$github/flake.lock" "$flake/flake.lock"; then
    agir "flake.lock différent de celui de GitHub (à y envoyer après une mise à jour)"
  fi
  # Âge du nixpkgs principal, celui de l'entrée "nixpkgs" de la racine
  date_=$(tr -d ' \n' < "$flake/flake.lock" | {
      lock=$(cat)
      nom=$(sed -n 's/.*"root":{"inputs":{[^}]*"nixpkgs":"\([^"]*\)".*/\1/p' <<< "$lock")
      sed -n "s/.*\"$nom\":{\"locked\":{\"lastModified\":\([0-9]*\).*/\1/p" <<< "$lock"
    } || true)
  if [ -n "$date_" ]; then
    age=$(jours "$date_")
    if [ "$age" -gt 30 ]; then agir "nixpkgs date de $age jours    nix flake update"
    else bon "nixpkgs date de $age jour(s)"
    fi
  fi
fi


echo
if [ "$actions" -eq 0 ]; then echo "Tout va bien."
else echo "$actions point(s) à regarder."
fi
