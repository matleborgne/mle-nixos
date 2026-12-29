#!/usr/bin/env bash

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Affiche en YAML le matériel d'une machine
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
#
# Usage : hardware-configuration.sh [racine]
#
# Rien n'est écrit sur le disque : le YAML sort sur stdout,
# les avertissements sur stderr. Le résultat est prévu pour un
# fichier sops/prive-<nom>.yaml, lu par scripts/rebuild.sh
#
# Les options de montage sont nettoyées puis complétées (noatime,
# nofail...) : voir corrige_options
#
# racine : /mnt pendant une installation depuis l'ISO. Deviné tout
# seul si le dépôt est dans /mnt/etc/nixos/build
#
# AVANT DE L'EXÉCUTER
#   1. Ouvrir les partitions LUKS (cryptsetup open ...)
#   2. Monter toutes les partitions, y compris les mount-bind

set -euo pipefail
PATH=$PATH:/run/current-system/sw/bin


# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Variables
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

keyfile="/etc/keys/keyfile.key" # change with your value here
swapfile="/var/swap/swapfile"

current=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
repo=$( dirname "$current" )

# Préfixe (/mnt) à retirer de tous les chemins
case "$repo" in
  */etc/nixos/build) prefix="${repo%/etc/nixos/build}" ;;
  *)                 prefix="" ;;
esac
if [ $# -gt 0 ]; then
  case "$1" in
    /*) prefix="${1%/}" ;;
    *)  echo "Usage : hardware-configuration.sh [racine, ex : /mnt]" >&2; exit 1 ;;
  esac
fi


# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Fonctions
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

die()  { echo "Erreur : $*" >&2; exit 1; }
warn() { echo "Attention : $*" >&2; }

# Le YAML est affiché d'un bloc à la fin : rien ne sort en cas d'erreur
yaml=""
# ligne <niveau> <texte> : 4 espaces par niveau, comme sops
ligne() { yaml+="$(printf '%*s' $(( $1 * 4 )) '')$2"$'\n'; }

# Texte entre guillemets, pour une clé ou une valeur
q() {
  local s="${1//\\/\\\\}"
  printf '"%s"' "${s//\"/\\\"}"
}

# /mnt/boot -> /boot ; /mnt -> /
strip_prefix() {
  local p="${1#"$prefix"}"
  printf '%s' "${p:-/}"
}

# UUID de la partition chiffrée derrière un mapping LUKS, lu sans être root
luks_uuid() {
  local d id
  for d in /sys/block/dm-*/dm; do
    [ -r "$d/name" ] && [ "$(cat "$d/name")" = "$1" ] || continue
    id=$(cat "$d/uuid")                    # CRYPT-LUKS2-<32 caractères>-<nom>
    if [[ "$id" =~ ^CRYPT-LUKS[12]-([0-9a-f]{8})([0-9a-f]{4})([0-9a-f]{4})([0-9a-f]{4})([0-9a-f]{12})- ]]; then
      ( IFS=-; echo "${BASH_REMATCH[*]:1}" )
      return
    fi
  done
  echo "${1#luks-}"                        # Repli : nom standard luks-<UUID>
}

# options_utiles <type> <options> : une option par ligne, sans les valeurs
# par défaut du noyau ni ce que NixOS ajoute lui-même
options_utiles() {
  local type="$1" o optlist
  IFS=, read -ra optlist <<< "$2"

  # fmask=X,dmask=X -> umask=X
  if [[ ",$2," =~ ,fmask=([0-7]+), ]]; then
    local masque="${BASH_REMATCH[1]}"
    if [[ ",$2," == *",dmask=$masque,"* ]]; then
      [ "$masque" = 0022 ] || echo "umask=$masque"
      type+="-masque"
    fi
  fi

  for o in "${optlist[@]}"; do
    case "$type:$o" in
      *:defaults|*:rw|*:relatime|*:seclabel|*:x-initrd.mount)  ;;
      *-masque:fmask=*|*-masque:dmask=*)                       ;;
      vfat*:codepage=437|vfat*:iocharset=iso8859-1)            ;;
      vfat*:shortname=mixed|vfat*:errors=remount-ro)           ;;
      ext4:data=ordered)                                       ;;
      btrfs:ssd|btrfs:discard=async|btrfs:space_cache*)        ;;
      btrfs:subvolid=*|btrfs:subvol=/)                         ;;
      xfs:attr2|xfs:inode64|xfs:noquota)                       ;;
      xfs:logbufs=8|xfs:logbsize=32k)                          ;;
      *) echo "$o" ;;
    esac
  done
}

# a <option> : vrai si l'option est déjà dans optlist (x= : quelle que soit la valeur)
a() {
  local o
  for o in "${optlist[@]}"; do
    [ "$o" = "$1" ] && return 0
    [[ "$1" == *= && "$o" == "$1"* ]] && return 0
  done
  return 1
}

# ajoute <option> [contraire] : sauf si elle ou son contraire est déjà choisi
ajoute() {
  a "$1" && return 0
  [ $# -gt 1 ] && a "$2" && return 0
  optlist+=("$1")
}

# corrige_options <point de montage> <type> : complète optlist
corrige_options() {
  local o garde=()

  # Partition EFI : lisible par root seulement
  case "$2:$1" in vfat:/efi|vfat:/boot|vfat:/boot/efi)
    for o in "${optlist[@]}"; do
      case "$o" in umask=*|fmask=*|dmask=*) ;; *) garde+=("$o") ;; esac
    done
    optlist=("umask=0077" "${garde[@]}")
    return ;;
  esac

  # Pas d'écriture à chaque lecture. Un bind reprend les options de sa source
  [ "$2" = none ] || ajoute noatime strictatime

  # Montages indispensables au démarrage : surtout pas de nofail
  case "$1" in
    /|/boot|/boot/*|/nix|/nix/*|/home|/root|/usr|/var|/var/log|/var/lib|/tmp) return ;;
  esac

  # Données : la machine doit démarrer même si le disque est absent
  ajoute nofail
  [ "$2" = none ] && return
  a "x-systemd.device-timeout=" || ajoute "x-systemd.device-timeout=10s"

  # Disques de stockage : montés au premier accès
  case "$1" in
    /mnt/*|/media/*|/var/media/*|/srv|/srv/*)
      for o in "${optlist[@]}"; do
        case "$o" in nosuid|nodev) ;; *) garde+=("$o") ;; esac
      done
      optlist=("${garde[@]}")
      ajoute x-systemd.automount ;;
  esac
}

# affiche_montage <point de montage> <device> <type> <options>
affiche_montage() {
  local o
  mapfile -t optlist < <(options_utiles "$3" "$4")
  corrige_options "$1" "$3"

  ligne 2 "$(q "$1"):"
  ligne 3 "device: $(q "$2")"
  ligne 3 "fsType: $(q "$3")"
  if [ "${#optlist[@]}" -gt 0 ]; then
    ligne 3 "options:"
    for o in "${optlist[@]}"; do ligne 4 "- $(q "$o")"; done
  fi
  vus["$1"]=1
}


# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Analyse du disque racine
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

rootmount="${prefix:-/}"
rootid=$(findmnt --noheadings --output UUID --mountpoint "$rootmount" || true)
[ -n "$rootid" ] || die "aucune partition montée sur $rootmount (montez-la d'abord)"

# Nom et type du périphérique qui porte le système de fichiers racine
# (crypt = LUKS simple ; raid1, raid5... = RAID, éventuellement sur LUKS)
rootinfo=$(lsblk --raw --noheadings --output UUID,NAME,TYPE \
  | awk -v u="$rootid" '$1 == u { print $2, $3; exit }')
rootname="" ; roottype=""
read -r rootname roottype <<< "$rootinfo" || true
roottype="${roottype%%[0-9]*}"

# Mappings LUKS déchiffrés par l'initrd (donc à ne pas mettre dans crypttab)
initrd_luks=()

case "$roottype" in
  crypt)
    initrd_luks+=("$rootname")
    ;;
  raid)
    # Chaque membre du RAID est un mapping LUKS : /proc/mdstat -> /sys/block/<dm>/dm/name
    while read -r member; do
      if [ -r "/sys/block/$member/dm/name" ]; then
        initrd_luks+=("$(cat "/sys/block/$member/dm/name")")
      fi
    done < <(awk -v m="$rootname" '$1 == m { for (i = 5; i <= NF; i++) print $i }' /proc/mdstat \
               | sed 's/\[.*//')
    ;;
esac


# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Systèmes de fichiers
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

ligne 0 "nixos:"
ligne 1 "fileSystems:"

# Un disque en automount n'est visible qu'après un premier accès
if [ -z "$prefix" ]; then
  while read -r target; do
    case "$target" in /proc/*) continue ;; esac
    stat "$(printf '%b' "$target")/." > /dev/null 2>&1 || true
  done < <(findmnt --raw --noheadings --types autofs --output TARGET || true)
fi

declare -A vus
efi=""
crypttab_luks=()
declare -A crypttab_options

while read -r source uuid target fstype options fsroot; do

  # Ligne incomplète (UUID absent -> colonnes décalées) : on l'ignore
  [ -n "$fsroot" ] || continue

  target=$(printf '%b' "$target")    # \x20 -> espace
  fsroot=$(printf '%b' "$fsroot")

  # Pendant une installation, ne garder que ce qui est sous /mnt
  if [ -n "$prefix" ]; then
    case "$target" in
      "$prefix"|"$prefix"/*) ;;
      *) continue ;;
    esac
  fi
  mountpoint=$(strip_prefix "$target")

  # Exclusions : lecture seule, systèmes distants/FUSE, montages temporaires
  case ",$options," in *,ro,*) continue ;; esac
  case "$fstype" in fuse*|*gocryptfs*|*sshfs*) continue ;; esac
  case "$mountpoint" in /run/media/*|*/resolv*) continue ;; esac

  device="/dev/disk/by-uuid/$uuid"
  bind=false

  # Mount-bind : le montage ne part pas de la racine du système de fichiers.
  # (btrfs : les sous-volumes passent par l'option subvol=, pas par un bind)
  if [ "$fsroot" != "/" ] && [ "$fstype" != "btrfs" ]; then
    base=$(findmnt --raw --noheadings --source "$source" --output TARGET,FSROOT \
             | awk '$2 == "/" { print $1; exit }' || true)

    if [ -z "$base" ]; then
      warn "$mountpoint : montage bind sans source identifiable, ignoré"
      continue
    fi

    base=$(strip_prefix "$(printf '%b' "$base")")
    device="${base%/}$fsroot"
    fstype="none"
    options="bind"
    bind=true
  fi

  # /etc/fstab contient ce qui a été choisi (nofail, x-systemd...), que le
  # noyau n'affiche pas. Pendant une installation, il n'existe pas encore
  if [ -z "$prefix" ]; then
    declarees=$(findmnt --fstab --noheadings --output OPTIONS --mountpoint "$mountpoint" 2>/dev/null \
                  | head -n 1 || true)
    [ -z "$declarees" ] || options="$declarees"
  fi

  affiche_montage "$mountpoint" "$device" "$fstype" "$options"

  # Point de montage UEFI
  if [ "$fstype" = vfat ]; then
    case "$mountpoint" in /efi|/boot|/boot/efi) efi="$mountpoint" ;; esac
  fi

  # Disque chiffré, hors racine : à ouvrir par crypttab
  if ! $bind && [ "$(lsblk --nodeps --noheadings --output TYPE "$source" 2>/dev/null || true)" = crypt ]; then
    name="${source#/dev/mapper/}"
    if [[ " ${initrd_luks[*]} ${crypttab_luks[*]} " != *" $name "* ]]; then
      crypttab_luks+=("$name")
      # Montage facultatif : son déchiffrement doit l'être aussi
      crypttab_options["$name"]="luks"
      if a nofail; then crypttab_options["$name"]="luks,nofail"; fi
    fi
  fi

done < <(findmnt --real --raw --noheadings --uniq --nofsroot \
           --output SOURCE,UUID,TARGET,FSTYPE,OPTIONS,FSROOT)

# Disques déclarés dans la config installée, mais absents en ce moment
crypttab_absents=()
if [ -z "$prefix" ]; then
  absents=false
  while read -r device target fstype options; do
    target=$(printf '%b' "$target")
    case "$device" in /dev/disk/by-*) ;; *) continue ;; esac
    [ -z "${vus["$target"]:-}" ] || continue
    case "$target" in /*) ;; *) continue ;; esac
    warn "$target : disque absent, repris de la config installée"
    affiche_montage "$target" "$device" "$fstype" "$options"
    absents=true
  done < <(findmnt --fstab --raw --noheadings --output SOURCE,TARGET,FSTYPE,OPTIONS 2>/dev/null || true)

  # S'il manque un disque, garder aussi les lignes crypttab non retrouvées
  if $absents && [ -r /etc/crypttab ]; then
    while read -r name reste; do
      case "$name" in ""|"#"*) continue ;; esac
      [[ " ${initrd_luks[*]} ${crypttab_luks[*]} " == *" $name "* ]] \
        || crypttab_absents+=("$name $reste")
    done < /etc/crypttab
  fi
fi


# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Swapfile
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

sudo=""; [ "$(id -u)" -eq 0 ] || sudo="sudo"
offset="" ; swapid=""

if $sudo test -f "$prefix$swapfile"; then
  # Garder la taille réelle : NixOS recrée le fichier si elle change,
  # ce qui casserait resume_offset
  swapsize=$(( $($sudo stat -c %s "$prefix$swapfile") / 1024 / 1024 ))

  read -r swapid swapfs < <(findmnt --noheadings --output UUID,FSTYPE --target "$prefix$swapfile") || true
  if [ "$swapfs" = btrfs ]; then
    warn "swapfile sur btrfs : hibernation non configurée"
  else
    offset=$($sudo filefrag -v "$prefix$swapfile" \
               | awk '$1 == "0:" { sub(/\.\..*/, "", $4); print $4; exit }' || true)
  fi
else
  swapsize=$(( $(awk '/MemTotal/ { print $2 }' /proc/meminfo) / 1024 ))
  warn "swapfile absent : hibernation non configurée (relancer le script après le premier boot)"
fi

ligne 1 "swapDevices:"
ligne 2 "- device: $(q "$swapfile")"
ligne 2 "  size: $swapsize"


# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Démarrage : UEFI, hibernation, déchiffrement du disque racine
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

if [ -n "$efi$offset" ] || [ "${#initrd_luks[@]}" -gt 0 ]; then
  ligne 1 "boot:"
fi

if [ -n "$efi" ]; then
  ligne 2 "loader:"
  ligne 3 "efi:"
  ligne 4 "efiSysMountPoint: $(q "$efi")"
fi

if [ -n "$offset" ]; then
  ligne 2 "resumeDevice: $(q "/dev/disk/by-uuid/$swapid")"
  ligne 2 "kernelParams:"
  ligne 3 "- $(q "resume_offset=$offset")"
fi

if [ "${#initrd_luks[@]}" -gt 0 ]; then
  ligne 2 "initrd:"
  ligne 3 "luks:"
  ligne 4 "devices:"
  for name in "${initrd_luks[@]}"; do
    ligne 5 "$(q "$name"):"
    ligne 6 "device: $(q "/dev/disk/by-uuid/$(luks_uuid "$name")")"
    ligne 6 "allowDiscards: true"
    ligne 6 "keyFile: \"/keyfile1.bin\""
  done
  ligne 3 "secrets:"
  ligne 4 "\"keyfile1.bin\": $(q "$keyfile")"
fi


# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# CRYPTTAB : disques chiffrés montés, hors disque racine
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

if [ $(( ${#crypttab_luks[@]} + ${#crypttab_absents[@]} )) -gt 0 ]; then
  ligne 1 "environment:"
  ligne 2 "etc:"
  ligne 3 "crypttab:"
  ligne 4 "text: |"
  for name in "${crypttab_luks[@]}"; do
    ligne 5 "$name /dev/disk/by-uuid/$(luks_uuid "$name") $keyfile ${crypttab_options["$name"]}"
  done
  for l in "${crypttab_absents[@]}"; do ligne 5 "$l"; done
fi


# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
# Matériel détecté -> modules mle.hardware
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

modules=()

# Cartes PCI, "classe fabricant:modèle", lues directement dans le noyau
pci=""
for d in /sys/bus/pci/devices/*; do
  [ -r "$d/device" ] || continue
  pci+="$(cat "$d/class") $(cat "$d/vendor"):$(cat "$d/device")"$'\n'
done

# Microcode et firmware du CPU
case "$(grep -m1 vendor_id /proc/cpuinfo | awk '{ print $NF }')" in
  AuthenticAMD) modules+=(amdcpu) ;;
  GenuineIntel) modules+=(intelcpu) ;;
esac

# Carte graphique : classe 0x03 (priorité Nvidia > AMD > Intel)
gpu=$(grep "^0x03" <<< "$pci" || true)
case "$gpu" in
  *" 0x10de:"*) modules+=(nvidia) ;;
  *" 0x1002:"*) modules+=(amdgpu) ;;
  *" 0x8086:"*) modules+=(intelgpu) ;;
esac

# Cartes réseau Realtek rapides, toutes gérées par le pilote r8169 :
#   RTL8125 (2,5 Gb/s) : 8125, 8162, 3000 (Killer E3000)
#   RTL8126 (5 Gb/s)   : 8126, 5000 (Killer E5000)
#   RTL8127 (10 Gb/s)  : 8127
if grep -qE " 0x10ec:0x(8125|8162|3000|8126|5000|8127)$" <<< "$pci"; then
  modules+=(rtl8125)
fi

if [ "${#modules[@]}" -gt 0 ]; then
  ligne 1 "mle:"
  ligne 2 "hardware:"
  for m in "${modules[@]}"; do
    ligne 3 "$m:"
    ligne 4 "enable: true"
  done
fi


printf '%s' "$yaml"
