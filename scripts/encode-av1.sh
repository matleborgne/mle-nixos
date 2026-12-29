#!/usr/bin/env bash
# encode-hdr : encodage AV1 HDR (SVT-AV1 via ab-av1)
# avec correction automatique du Dolby Vision profil 5 (image rose/verte)
# et débruitage facultatif (-denoise : MVTools Degrain3 via VapourSynth).
#
# Le CRF est calculé à partir du VMAF (ab-av1, échantillons), avec V = VMAF de
# base (-vmaf, défaut 95) et une plage CRF A-B (-crf, défaut 22-26) :
#   cV = CRF pour VMAF V
#     cV < A              -> A (plancher)
#     A <= cV <= B        -> cV
#     cV > B              -> cV1 = CRF pour VMAF V+1, qui prime :
#       cV1 > B+4         -> B (plafond)
#       B <= cV1 <= B+4   -> milieu de la plage, (A+B)/2
#       cV1 < B           -> cV1 (plancher A)
#   Avec les valeurs par défaut : V = 95, A = 22, B = 26, B+4 = 30, milieu = 24.
#   (CRF par pas de 0,25 : le CRF retenu peut être décimal, ex. 24.75)
#
# Avec -denoise : la source est débruitée par VapourSynth (MVTools Degrain3).
# La recherche du CRF se fait sur des extraits DÉJÀ débruités, l'encodage
# final passe par av1an avec les mêmes réglages SVT-AV1, les couleurs et
# métadonnées HDR étant lues sur la source ; l'audio, les sous-titres et les
# chapitres sont ensuite recopiés depuis la source. Un encodage interrompu
# reprend là où il s'était arrêté en relançant la même commande.
# Les plugins VapourSynth (bestsource, mvtools) sont installés par mle.misc.av1.
# Tout le script est dans un bloc { … } : bash le lit en entier avant de
# l'exécuter, donc remplacer ce fichier pendant un encodage est sans danger.
{
set -euo pipefail

usage() {
  cat <<EOF
Usage : ${0##*/} [options] <source> [-- options ab-av1 pour l'encodage final]

Options :
  -vmaf V              VMAF de base (défaut : 95) ; l'étape suivante vise V+1
  -crf A-B             plage CRF : A plancher, B plafond (défaut : 22-26)
  -crf N               CRF imposé : saute la recherche
  -sample-every D      un échantillon de 20 s toutes les D (défaut : 12m) ;
                       plus grand = recherche plus rapide mais moins précise
  -dv-fix MODE         correction Dolby Vision : auto (défaut), on ou off
  -free-cores N        cœurs physiques laissés libres, tirés au hasard dans le
                       CCD le plus faible (défaut : 2) ; si un encodage tourne
                       déjà, ses cœurs libres sont repris
  -cpus LISTE          liste fixe de CPU (ex. 0-13,16-29), désactive le tirage
  -allcores            utilise tous les cœurs : aucun cœur laissé libre
                       (la priorité basse est conservée)
  -o FICHIER           fichier de sortie (défaut : <source>.av1.mkv)
  -denoise [N]         débruite avant d'encoder (MVTools Degrain3, via av1an) ;
                       N = force, de 100 (léger) à 2000 (défaut : 1000).
                       Fonds trop lisses : essayer 400 à 600
  -grain N             avec -denoise : ajoute un grain synthétique, de 1 à 64
                       (8 = léger), généré à la lecture
  -workers N           avec -denoise : workers av1an en parallèle (défaut : 4)
  -keep                avec -denoise : garde le dossier de travail à la fin
  -tmux                lance l'encodage dans tmux : il survit à la fermeture du
                       terminal (automatique si une connexion distante est détectée)
  -no-tmux             n'utilise jamais tmux, même à distance
  -h, -help            affiche cette aide

Chaque option s'écrit aussi avec deux tirets (--vmaf) ou avec = (-vmaf=94).

Exemples :
  ${0##*/} film.mkv
  ${0##*/} film.mkv -vmaf 94 -crf 22-26
  ${0##*/} -crf 24 film.mkv -o film.av1.mkv -- --acodec libopus
  ${0##*/} film.mkv -denoise -vmaf 94 -crf 24-28
EOF
}

erreur() { echo "Erreur : $*" >&2; echo "Voir « ${0##*/} -help »." >&2; exit 1; }
nombre() { [[ $1 =~ ^[0-9]+([.][0-9]+)?$ ]]; }
calc() { awk "BEGIN { printf \"%g\", $1 }"; }   # calcul décimal (bash : entiers seuls)

# --- Lecture des arguments -------------------------------------------------------
vmaf=95 crf_opt=22-26 sample_every=12m dv_fix=auto free_cores=2 cpus_opt='' src=''
output='' denoise=0 force=1000 grain=0 workers=4 keep=0 allcores=0 free_cores_opt=0 tmux_mode=auto
args_origine=("$@")   # pour relancer la même commande dans tmux
extra=()   # options passées telles quelles à l'encodage final (après --)

besoin_valeur() { [[ $2 -ge 2 ]] || erreur "l'option $1 attend une valeur."; }

while [[ $# -gt 0 ]]; do
  opt=$1 val=''
  # Formes -opt=valeur et --opt=valeur
  if [[ $opt == -*=* ]]; then val=${opt#*=}; opt=${opt%%=*}; fi
  case ${opt#-} in
    -) shift; extra=("$@"); break ;;                       # « -- »
    denoise | -denoise)
      denoise=1; shift
      if [[ -n $val ]]; then force=$val
      # « -denoise 500 » : un nombre seul est la force, sauf si c'est un fichier
      elif [[ ${1:-} =~ ^[0-9]+$ && ! -e $1 ]]; then force=$1; shift; fi ;;
    keep | -keep)       keep=1; shift ;;
    allcores | -allcores) allcores=1; shift ;;
    tmux | -tmux)       tmux_mode=on; shift ;;
    no-tmux | -no-tmux) tmux_mode=off; shift ;;
    vmaf | -vmaf | crf | -crf | sample-every | -sample-every | \
    dv-fix | -dv-fix | free-cores | -free-cores | cpus | -cpus | \
    o | output | -output | workers | -workers | grain | -grain)
      if [[ -z $val ]]; then besoin_valeur "$opt" $#; val=$2; shift; fi
      shift
      case ${opt##*-} in
        vmaf)  vmaf=$val ;;
        crf)   crf_opt=$val ;;
        every) sample_every=$val ;;
        fix)   dv_fix=$val ;;
        cores) free_cores=$val; free_cores_opt=1 ;;
        cpus)  cpus_opt=$val ;;
        o | output) output=$val ;;
        workers) workers=$val ;;
        grain) grain=$val ;;
      esac ;;
    h | help | -help) usage; exit 0 ;;
    *)
      [[ $opt == -* ]] && erreur "option inconnue '$opt' (les options d'ab-av1 vont après --)."
      [[ -z $src ]] || erreur "une seule source attendue ('$src' puis '$opt')."
      src=$opt; shift ;;
  esac
done

[[ -n $src ]] || { usage >&2; exit 1; }
[[ -f $src ]] || erreur "fichier '$src' introuvable."

# VMAF : V+1 doit rester <= 100
if ! nombre "$vmaf" || ! awk -v v="$vmaf" 'BEGIN { exit !(v > 0 && v <= 99) }'; then
  erreur "-vmaf doit être un nombre entre 0 et 99 (reçu '$vmaf')."
fi
vmaf1=$(calc "$vmaf + 1")

# CRF : « A-B » = plage, « N » = CRF imposé
crf_force=''
if [[ $crf_opt =~ ^([0-9]+([.][0-9]+)?)-([0-9]+([.][0-9]+)?)$ ]]; then
  crf_min=${BASH_REMATCH[1]} crf_max=${BASH_REMATCH[3]}
  # B - A >= 1 pour que chaque étape ait de la place ; B + 4,25 <= 63 (max SVT-AV1)
  awk -v a="$crf_min" -v b="$crf_max" 'BEGIN { exit !(a >= 1 && b - a >= 1 && b + 4.25 <= 63) }' ||
    erreur "plage -crf invalide '$crf_opt' : il faut A >= 1, B - A >= 1 et B <= 58,75."
elif nombre "$crf_opt"; then
  crf_force=$crf_opt
else
  erreur "-crf attend une plage A-B (ex. 22-26) ou un CRF (ex. 24), reçu '$crf_opt'."
fi

[[ $sample_every =~ ^[0-9]+(s|m|h|min)?$ ]] || erreur "durée invalide pour -sample-every : '$sample_every' (ex. 12m)."
[[ $dv_fix =~ ^(auto|on|off)$ ]] || erreur "-dv-fix doit valoir auto, on ou off."
[[ $free_cores =~ ^[0-9]+$ && $free_cores -ge 1 ]] || erreur "-free-cores doit être un entier >= 1."
[[ -z $cpus_opt || $cpus_opt =~ ^[0-9]+(-[0-9]+)?(,[0-9]+(-[0-9]+)?)*$ ]] || erreur "liste -cpus invalide '$cpus_opt' (ex. 0-13,16-29)."
if [[ $allcores == 1 ]]; then
  [[ -z $cpus_opt ]] || erreur "-allcores et -cpus sont incompatibles."
  [[ $free_cores_opt == 0 ]] || erreur "-allcores et -free-cores sont incompatibles."
fi
[[ $workers =~ ^[0-9]+$ && $workers -ge 1 ]] || erreur "-workers doit être un entier >= 1."
[[ $force =~ ^[1-9][0-9]{2,3}$ && $force -le 2000 ]] || erreur "la force de -denoise doit être un entier de 100 à 2000 (reçu '$force')."
[[ $grain =~ ^(0|[1-9][0-9]?)$ && $grain -le 64 ]] || erreur "-grain doit être un entier de 0 à 64 (reçu '$grain')."
[[ $grain == 0 || $denoise == 1 ]] || erreur "-grain ne s'utilise qu'avec -denoise."
if [[ $denoise == 1 ]]; then
  [[ ${#extra[@]} -eq 0 ]] || erreur "les options ab-av1 après -- ne s'appliquent pas avec -denoise (l'encodage final passe par av1an)."
  [[ $dv_fix != on ]] || erreur "-dv-fix on n'est pas compatible avec -denoise."
fi

# --- Ctrl+C --------------------------------------------------------------------
# ab-av1 intercepte Ctrl+C et sort avec un code d'erreur ordinaire : une boucle
# « for » passerait alors au film suivant. On meurt donc du signal lui-même,
# ce qui arrête aussi la boucle qui a lancé le script.
interrompre() { trap - INT; kill -INT $$; }
trap interrompre INT

# --- tmux : survivre à une déconnexion --------------------------------------------
# Affiche le type de connexion distante, ou échoue si la session est locale.
connexion_distante() {
  if [[ -n ${SSH_CONNECTION:-}${SSH_TTY:-} ]]; then echo "SSH"
  elif [[ -n ${XRDP_SESSION:-} ]]; then echo "bureau à distance (xrdp)"
  elif [[ -n ${XDG_SESSION_ID:-} &&
          $(loginctl show-session "$XDG_SESSION_ID" -p Remote --value 2>/dev/null) == yes ]]; then
    echo "session distante"
  else return 1; fi
}

# Déjà dans tmux ou screen : rien à faire
if [[ $tmux_mode != off && -z ${TMUX:-}${STY:-} ]]; then
  motif=''
  if [[ $tmux_mode == on ]]; then motif="option -tmux"
  elif distante=$(connexion_distante); then motif="connexion détectée : $distante"; fi

  if [[ -n $motif ]] && ! command -v tmux >/dev/null; then
    [[ $tmux_mode == auto ]] || erreur "tmux n'est pas installé."
    echo ">> Attention : $motif, mais tmux n'est pas installé : l'encodage s'arrêtera à la déconnexion." >&2
  elif [[ -n $motif ]]; then
    session=${src##*/}
    session=encode-${session%.*}
    session=${session//[^a-zA-Z0-9_-]/_}   # tmux interdit . et : dans les noms

    # Sans « linger », systemd arrête la slice encodage à la fermeture de la
    # dernière session de l'utilisateur, même si tmux survit.
    avis=''
    if [[ $(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null) == no ]]; then
      avis=">> ATTENTION : linger désactivé. Si c'est ta seule session ouverte, systemd arrêtera l'encodage à la déconnexion (NixOS : users.users.$(id -un).linger = true;)"
    fi

    # Code de fin de l'encodage, écrit par la fenêtre tmux
    code_fin=${XDG_RUNTIME_DIR:-/tmp}/encode-hdr-$UID-$session.code

    if tmux has-session -t "=$session" 2>/dev/null; then
      echo ">> Session tmux « $session » déjà ouverte pour cette source : rattachement"
    else
      echo ">> Lancement dans tmux ($motif), session « $session »"
      rm -f -- "$code_fin"
      # La fenêtre reste ouverte à la fin, pour lire le résultat au retour
      # shellcheck disable=SC2016  # variables lues par le bash -c, pas ici
      tmux new-session -d -s "$session" -c "$PWD" "$BASH" -c '
        trap : INT   # Ctrl+C arrête l encodage, pas cette fenêtre
        [[ -z $1 ]] || printf "%s\n" "$1"
        code_fin=$2
        shift 2
        "$@"; rc=$?
        echo "$rc" >"$code_fin"
        printf "\n>> Fin (code %s). Entrée pour fermer cette fenêtre. " "$rc"
        read -r _' _ "$avis" "$code_fin" "$BASH" "$(realpath -- "${BASH_SOURCE[0]}")" "${args_origine[@]}"
    fi
    echo ">> Pour y revenir : tmux attach -t $session   (détacher : Ctrl+B puis D)"
    [[ -t 0 && -t 1 ]] || exit 0
    tmux attach-session -t "=$session" || true
    # Détaché, tué ou interrompu par Ctrl+C : on arrête aussi une éventuelle
    # boucle, qui lancerait sinon le film suivant en parallèle.
    [[ -s $code_fin ]] || interrompre
    rc=$(<"$code_fin")
    [[ $rc != 130 ]] || interrompre
    exit "$rc"
  fi
fi

# --- Choix des CPU -------------------------------------------------------------
# Tire au hasard -free-cores cœurs physiques (défaut 2) et exclut leurs deux
# threads SMT : le bureau garde des cœurs entiers.
# Si un autre encode-hdr tourne déjà, on reprend ses cœurs libres au lieu d'en
# tirer de nouveaux, pour que le bureau garde toujours les mêmes cœurs libres.
sysfs_cpu=${ENCODE_HDR_SYSFS:-/sys/devices/system/cpu}   # modifiable pour les tests

# Une ligne par CCD (identifié par son cache L3) : « id_L3 score_moyen cœurs »,
# du CCD le plus faible au plus fort. Le score d'un cœur est son classement
# AMD preferred core (à défaut, sa performance CPPC ou sa fréquence max).
lister_ccd() {
  local cpu core cache d f s
  lscpu -p=CPU,CORE,CACHE | grep -v '^#' | while IFS=, read -r cpu core cache; do
    d=$sysfs_cpu/cpu$cpu
    s=0
    for f in "$d/cpufreq/amd_pstate_prefcore_ranking" "$d/acpi_cppc/highest_perf" \
             "$d/cpufreq/cpuinfo_max_freq"; do
      if [[ -r $f ]]; then s=$(<"$f"); break; fi
    done
    echo "${cache##*:} $core $s"
  done | awk '
    !(($1, $2) in vu) {
      vu[$1, $2] = 1; somme[$1] += $3; n[$1]++
      coeurs[$1] = coeurs[$1] (coeurs[$1] == "" ? "" : ",") $2
    }
    END { for (l in somme) printf "%s %.1f %s\n", l, somme[l] / n[l], coeurs[l] }' |
    sort -k2,2n -k1,1nr   # score croissant ; à égalité, le CCD au plus grand id
}

# Tire au hasard -free-cores cœurs physiques dans le CCD le plus faible :
# le CCD le plus rapide reste entièrement à l'encodage.
tirer_coeurs() {
  local faible
  faible=$(lister_ccd | head -n1 | cut -d' ' -f3)
  tr ',' '\n' <<<"$faible" | shuf -n "$free_cores" | sort -n | paste -sd,
}

# Cherche un encodeur lancé hors de ce mécanisme (ancienne version du script,
# av1an via « enc »…) et affiche les CPU auxquels il est limité.
detecter_encodage_externe() {
  local all d comm allowed
  all=$(awk '/^Cpus_allowed_list:/ { print $2 }' /proc/self/status)
  for d in /proc/[0-9]*; do
    { comm=$(<"$d/comm"); } 2>/dev/null || continue
    case $comm in
      ab-av1 | av1an | SvtAv1EncApp) ;;
      *) continue ;;
    esac
    allowed=$(awk '/^Cpus_allowed_list:/ { print $2 }' "$d/status" 2>/dev/null) || continue
    if [[ -n $allowed && $allowed != "$all" ]]; then
      echo "$allowed"
      return 0
    fi
  done
  return 1
}

# Convertit une liste de CPU autorisés (ex. 0-9,12-21) en cœurs physiques
# dont aucun thread n'est autorisé, c'est-à-dire les cœurs laissés libres.
coeurs_libres_depuis() {
  lscpu -p=CPU,CORE | awk -F, -v allowed="$1" '
    BEGIN {
      n = split(allowed, r, ",")
      for (i = 1; i <= n; i++) {
        m = split(r[i], b, "-")
        for (c = b[1]; c <= (m == 2 ? b[2] : b[1]); c++) ok[c] = 1
      }
    }
    !/^#/ { core[$2] = 1; if ($1 in ok) used[$2] = 1 }
    END { for (c in core) if (!(c in used)) print c }' | sort -n | paste -sd,
}

if [[ -n $cpus_opt ]]; then
  cpus=$cpus_opt
elif [[ $allcores == 1 ]]; then
  # Tous les CPU autorisés pour ce processus ; pas de verrou ni de cœurs libres
  cpus=$(awk '/^Cpus_allowed_list:/ { print $2 }' /proc/self/status)
  echo ">> Tous les cœurs utilisés (-allcores)"
else
  state_dir=${XDG_RUNTIME_DIR:-/tmp/encode-hdr-$UID}/encode-hdr
  mkdir -p "$state_dir"
  cores_file=$state_dir/free-cores

  # fd 8 : verrou de décision (un seul lancement à la fois choisit les cœurs)
  # fd 9 : verrou « encodage en cours », tenu en partagé pendant tout l'encodage
  exec 8>"$state_dir/decision.lock" 9>"$state_dir/running.lock"
  flock -x 8

  if flock -n -x 9 || [[ ! -s $cores_file ]]; then
    # Aucun encode-hdr récent en cours : on regarde s'il tourne un autre encodeur
    free=
    if ext=$(detecter_encodage_externe); then
      free=$(coeurs_libres_depuis "$ext")
    fi
    if [[ -n $free ]]; then
      echo ">> Encodeur déjà lancé hors verrou (CPU $ext), reprise de ses cœurs libres"
    else
      free=$(tirer_coeurs)
      echo ">> Aucun encodage en cours, tirage au hasard dans le CCD le plus faible"
      lister_ccd | while read -r l3 score coeurs; do
        echo "   CCD (L3 $l3) : score moyen $score, cœurs $coeurs"
      done
    fi
    echo "$free" >"$cores_file"
  else
    free=$(<"$cores_file")
    echo ">> Encodage déjà en cours, reprise des mêmes cœurs libres"
  fi

  flock -s 9      # on rejoint les encodages en cours (verrou partagé)
  flock -u 8      # libère la décision pour le lancement suivant
  exec 8>&-

  cpus=$(lscpu -p=CPU,CORE | awk -F, -v free="$free" '
    BEGIN { n = split(free, f, ","); for (i = 1; i <= n; i++) skip[f[i]] = 1 }
    !/^#/ && !($2 in skip) { printf "%s%s", sep, $1; sep = "," }')
  echo ">> Cœurs physiques laissés libres : $free"
fi

# --- ffmpeg ------------------------------------------------------------------
# Celui de mle.misc.av1 a la même version de SVT-AV1 que SvtAv1EncApp : la
# recherche du CRF et l'encodage final utilisent ainsi le même encodeur.
ffmpeg_dir=${ENCODE_HDR_FFMPEG:-/etc/encode-av1/bin}
if [[ -x $ffmpeg_dir/ffmpeg ]]; then
  export PATH=$ffmpeg_dir:$PATH
else
  echo ">> Attention : $ffmpeg_dir absent (rebuild à faire ?), ffmpeg du système utilisé" >&2
fi
echo ">> ffmpeg : $(realpath -- "$(command -v ffmpeg)")"

# --- Analyse de la source ----------------------------------------------------
probe=$(ffprobe -v error -select_streams v:0 -show_streams -of json "$src")

dv_profile=$(jq -r '[.streams[0].side_data_list[]? | select(.dv_profile != null) | .dv_profile][0] // empty' <<<"$probe")
dv_compat=$(jq -r '[.streams[0].side_data_list[]? | select(.dv_profile != null) | .dv_bl_signal_compatibility_id][0] // empty' <<<"$probe")
transfer=$(jq -r '.streams[0].color_transfer // "inconnu"' <<<"$probe")

# Profil 5 = couche de base en IPTPQc2 propriétaire, sans repli HDR10
# (compatibility id 0) : sans remodelage DV, l'image sort rose/verte.
# Profils 7 et 8.x : la couche de base est déjà du HDR10, rien à faire.
case $dv_fix in
  on)  fix=1 ;;
  off) fix=0 ;;
  auto)
    if [[ $dv_profile == 5 || ( -n $dv_profile && $dv_compat == 0 ) ]]; then
      fix=1
    else
      fix=0
    fi ;;
  *) erreur "-dv-fix doit valoir auto, on ou off." ;;
esac

if [[ -n $dv_profile ]]; then
  echo ">> Dolby Vision détecté : profil $dv_profile (compatibility id ${dv_compat:-?})"
else
  echo ">> Pas de Dolby Vision"
fi
echo ">> Transfert : $transfer"

if [[ $fix == 0 && $transfer != smpte2084 && $transfer != arib-std-b67 ]]; then
  echo ">> Attention : la source ne semble pas HDR (transfert '$transfer')." >&2
fi

if [[ $denoise == 1 && $fix == 1 ]]; then
  erreur "Dolby Vision profil 5 : la correction des couleurs (libplacebo) n'est pas disponible avec -denoise."
fi

# --- Réglages d'encodage communs -----------------------------------------------
# Utilisés à l'identique par la recherche de CRF et par l'encodage final :
# un CRF trouvé avec d'autres réglages ne vaudrait rien. Avec -denoise, ils
# sont traduits pour SvtAv1EncApp (av1an) : voir plus bas.
svt_ab="tune=0:enable-overlays=1:scm=0"
# Débruitage : les fonds peu contrastés n'ont plus de grain pour masquer la
# compression. Variance Boost leur donne plus de débit.
[[ $denoise == 0 ]] || svt_ab+=":enable-variance-boost=1"
params=(
  --preset 1
  --keyint 10s
  --scd true
  --svt "$svt_ab"
)

if [[ $fix == 1 ]]; then
  echo ">> Correction Dolby Vision activée (libplacebo/Vulkan -> HDR10 PQ)"
  params+=(
    --pix-format yuv420p10le
    --enc-input init_hw_device=vulkan
    --vfilter "libplacebo=colorspace=bt2020nc:color_primaries=bt2020:color_trc=smpte2084:range=tv:format=yuv420p10le"
    --enc color_primaries=bt2020
    --enc color_trc=smpte2084
    --enc colorspace=bt2020nc
  )
fi

# Priorité basse réelle :
# - chrt --idle 0 : politique SCHED_IDLE, le processus ne tourne que quand
#   personne d'autre ne veut le CPU (nice seul est neutralisé par les cgroups
#   et l'autogroup du bureau) ;
# - systemd-run --slice=encodage.slice : place l'encodage dans la slice
#   systemd « encodage », définie dans la config NixOS avec CPUWeight=idle
#   (cède face aux autres applications) et MemoryMax=48G (plafond de RAM
#   commun à tous les encodages lancés par ce script et par « enc »).
launcher=(taskset -c "$cpus" chrt --idle 0)
if command -v systemd-run >/dev/null \
   && systemd-run --user --scope --quiet --slice=encodage.slice true 2>/dev/null; then
  launcher=(systemd-run --user --scope --quiet --slice=encodage.slice "${launcher[@]}")
  prio="SCHED_IDLE + slice encodage"
else
  prio="SCHED_IDLE"
fi

echo ">> CPU : $cpus ($prio)"

# Pas d'exec dans tout ce qui suit : le script reste en vie et garde le verrou
# d'encodage (fd 9) jusqu'à la fin, recherche comprise.
ab() { "${launcher[@]}" ab-av1 "$@"; }

search_input=$src                    # remplacé par les extraits débruités avec -denoise
sample_args=(--sample-every "$sample_every")

# crf_search <vmaf> <crf min> <crf max>
# Affiche le plus haut CRF de la plage qui atteint le VMAF, ou « none » si même
# le CRF min n'y arrive pas. Échoue en cas de vraie erreur (ffmpeg, etc.).
crf_search() {
  local out rc=0 c
  echo ">> Recherche du CRF pour VMAF $1 (plage $2-$3)" >&2
  out=$(ab crf-search -i "$search_input" "${params[@]}" "${sample_args[@]}" \
          --min-vmaf "$1" --min-crf "$2" --max-crf "$3" \
          --max-encoded-percent 1000 --stdout-format json) || rc=$?
  # CRF tel quel : pour SVT-AV1, ab-av1 cherche par pas de 0,25 (ex. 25.75)
  c=$(jq -r 'select(.type == "crf-search-done") | .crf' <<<"$out" | tail -n1)
  if [[ -n $c ]]; then
    echo "$c"
  elif grep -q '"crf-search-error"' <<<"$out"; then
    echo none
  else
    echo "Erreur : ab-av1 crf-search a échoué (code $rc)." >&2
    return 1
  fi
}

# vmaf_a <crf> : VMAF moyen des échantillons encodés à ce CRF
vmaf_a() {
  local out v
  out=$(ab sample-encode -i "$search_input" "${params[@]}" "${sample_args[@]}" --crf "$1" --stdout-format json)
  v=$(jq -r 'select(.type == "sample-encode-done") | .vmaf' <<<"$out" | tail -n1)
  [[ -n $v ]] || { echo "Erreur : pas de VMAF pour CRF $1." >&2; return 1; }
  echo ">> VMAF à CRF $1 : $v" >&2
  echo "$v"
}

# Comparaisons en décimal (les CRF vont par pas de 0,25, bash ne compte qu'en entiers)
superieur() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }

# --- Débruitage (-denoise) : préparation ------------------------------------------
# ab-av1 ne sait pas lire un script VapourSynth : la recherche du CRF se fait
# sur des extraits débruités, rendus ici en FFV1 (sans perte), et l'encodage
# final passe par av1an. Tout se passe dans un dossier de travail à côté de la
# sortie, qui permet de reprendre un encodage interrompu.
crf_repris=''
if [[ $denoise == 1 ]]; then
  # Plugins VapourSynth : NixOS les relie tous dans ce dossier. realpath donne
  # leur chemin dans le store, qui ne change pas si un rebuild a lieu pendant l'encodage.
  vs_plugins=${ENCODE_HDR_PLUGINS:-/run/current-system/sw/lib/vapoursynth}
  for p in bestsource.so libmvtools.so; do
    [[ -e $vs_plugins/$p ]] || erreur "plugin VapourSynth introuvable : $vs_plugins/$p (activer mle.misc.av1, puis rebuild)."
  done
  vs_bestsource=$(realpath -- "$vs_plugins/bestsource.so")
  vs_mvtools=$(realpath -- "$vs_plugins/libmvtools.so")

  src_abs=$(realpath -- "$src")
  output=${output:-${src%.*}.av1.mkv}
  workdir=${output%.*}.denoise-tmp
  etat=$workdir/etat
  mkdir -p "$workdir"

  # Empreinte des réglages qui déterminent le CRF : un encodage interrompu ne
  # peut être repris qu'avec les mêmes.
  empreinte="src=$src_abs vmaf=$vmaf crf=$crf_opt sample-every=$sample_every filtre=degrain3-v1"
  [[ $force == 1000 ]] || empreinte+=" force=$force"
  [[ $grain == 0 ]] || empreinte+=" grain=$grain"
  if [[ -s $etat ]]; then
    [[ $(sed -n 1p "$etat") == "$empreinte" ]] ||
      erreur "le dossier de travail '$workdir' vient d'un encodage avec d'autres réglages ; supprime-le ou relance avec les mêmes options."
    crf_repris=$(sed -n 2p "$etat")
    [[ -z $crf_repris ]] || echo ">> Reprise d'un encodage interrompu (dossier $workdir)"
  fi

  # Couleurs de la source, traduites pour SvtAv1EncApp (numéros AV1) et ffmpeg
  prim=$(jq -r '.streams[0].color_primaries // empty' <<<"$probe")
  trc=$(jq -r '.streams[0].color_transfer // empty' <<<"$probe")
  mat=$(jq -r '.streams[0].color_space // empty' <<<"$probe")
  plage=$(jq -r '.streams[0].color_range // empty' <<<"$probe")
  svt_coul=() ff_coul=()
  case $prim in
    bt709) n=1 ;; bt2020) n=9 ;; smpte170m) n=6 ;; bt470bg) n=5 ;; *) n='' ;;
  esac
  if [[ -n $n ]]; then svt_coul+=(--color-primaries "$n"); ff_coul+=(-color_primaries "$prim")
  else echo ">> Attention : primaires '${prim:-absentes}' non reconnues, laissées non spécifiées." >&2; fi
  case $trc in
    bt709) n=1 ;; smpte2084) n=16 ;; arib-std-b67) n=18 ;; smpte170m) n=6 ;; bt2020-10) n=14 ;; *) n='' ;;
  esac
  if [[ -n $n ]]; then svt_coul+=(--transfer-characteristics "$n"); ff_coul+=(-color_trc "$trc")
  else echo ">> Attention : transfert '${trc:-absent}' non reconnu, laissé non spécifié." >&2; fi
  case $mat in
    bt709) n=1 ;; bt2020nc) n=9 ;; bt2020c) n=10 ;; smpte170m) n=6 ;; bt470bg) n=5 ;; *) n='' ;;
  esac
  if [[ -n $n ]]; then svt_coul+=(--matrix-coefficients "$n"); ff_coul+=(-colorspace "$mat")
  else echo ">> Attention : matrice '${mat:-absente}' non reconnue, laissée non spécifiée." >&2; fi
  case $plage in
    tv) svt_coul+=(--color-range 0); ff_coul+=(-color_range tv) ;;
    pc) svt_coul+=(--color-range 1); ff_coul+=(-color_range pc) ;;
  esac

  # Métadonnées HDR10 fixes (mastering display, MaxCLL/MaxFALL) de la 1re image
  hdr=$(ffprobe -v error -select_streams v:0 -read_intervals '%+#1' -show_frames \
          -show_entries frame=side_data_list -of json "$src")
  mdcv=$(jq -r '
    def f: if type == "string" then (split("/") | (.[0] | tonumber) / (.[1] | tonumber)) else . end;
    def r: . * 10000 | round / 10000;
    [.frames[0].side_data_list[]? | select(.side_data_type == "Mastering display metadata")][0]
    | select(. != null and .max_luminance != null)
    | "G(\(.green_x|f|r),\(.green_y|f|r))B(\(.blue_x|f|r),\(.blue_y|f|r))R(\(.red_x|f|r),\(.red_y|f|r))WP(\(.white_point_x|f|r),\(.white_point_y|f|r))L(\(.max_luminance|f|r),\(.min_luminance|f|r))"
  ' <<<"$hdr")
  cll=$(jq -r '
    [.frames[0].side_data_list[]? | select(.side_data_type == "Content light level metadata")][0]
    | select(. != null) | "\(.max_content),\(.max_average)"
  ' <<<"$hdr")

  # Réglages SvtAv1EncApp = traduction exacte de « params » (ab-av1) plus haut :
  #   --preset 1 / --keyint 10s / --scd true / --svt tune=0:enable-overlays=1:scm=0:enable-variance-boost=1
  svt_v="--preset 1 --keyint 10s --scd 1 --tune 0 --enable-overlays 1 --scm 0 --enable-variance-boost 1 ${svt_coul[*]}"
  [[ -z $mdcv ]] || svt_v+=" --mastering-display $mdcv"
  [[ -z $cll ]] || svt_v+=" --content-light $cll"
  echo ">> Couleurs pour av1an : ${svt_coul[*]:-aucune}${mdcv:+, mastering display $mdcv}${cll:+, MaxCLL/MaxFALL $cll}"

  # Script VapourSynth de débruitage (MVTools Degrain3)
  py() { jq -Rn --arg s "$1" '$s'; }   # chaîne littérale Python (syntaxe JSON compatible)
  graphe=$(cat <<EOF
import vapoursynth as vs
core = vs.core
core.max_cache_size = 1024   # Mo par instance : av1an en lance une par worker

SRC = $(py "$src_abs")

for ns, path in (("bs", $(py "$vs_bestsource")), ("mv", $(py "$vs_mvtools"))):
    if not hasattr(core, ns):
        core.std.LoadPlugin(path)

src = core.bs.VideoSource(SRC)
clip = core.resize.Point(src, format=vs.YUV420P16)

# Pré-filtre (flou fort) : sert UNIQUEMENT à estimer le mouvement
pre = core.std.BoxBlur(clip, planes=[0], hradius=3, vradius=3, hpasses=2, vpasses=2)

sup_search = core.mv.Super(pre,  pel=1, hpad=32, vpad=32)
sup_render = core.mv.Super(clip, pel=1, hpad=32, vpad=32, levels=1)

an = dict(blksize=32, overlap=16, truemotion=False)
vecs = [core.mv.Analyse(sup_search, isb=b, delta=d, **an)
        for d in (1, 2, 3) for b in (True, False)]

den = core.mv.Degrain3(clip, sup_render, *vecs, thsad=$force, thsadc=$((force * 6 / 10)))

out = core.resize.Point(den, format=vs.YUV420P10, dither_type="error_diffusion")
EOF
)
  printf '%s\nout.set_output()\n' "$graphe" >"$workdir/debruitage.vpy"

  # Script des extraits : même graphe, puis 20 s toutes les -sample-every,
  # découpés APRÈS débruitage (le filtre temporel voit les images voisines).
  case $sample_every in
    *min) every_s=$(( ${sample_every%min} * 60 )) ;;
    *h)   every_s=$(( ${sample_every%h} * 3600 )) ;;
    *m)   every_s=$(( ${sample_every%m} * 60 )) ;;
    *s)   every_s=${sample_every%s} ;;
    *)    every_s=$sample_every ;;
  esac
  cat >"$workdir/extraits.vpy" <<EOF
$graphe

EVERY, DUREE = $every_s, 20
fps = out.fps.numerator / out.fps.denominator if out.fps.numerator else 24.0
n = out.num_frames
seg = max(1, round(DUREE * fps))
count = max(1, int(n / fps // EVERY))
if count * seg >= n * 0.85:
    extraits = out
else:
    parts = []
    for i in range(count):
        start = min(max(0, int((i + 0.5) * n / count - seg / 2)), n - seg)
        parts.append(out[start:start + seg])
    extraits = core.std.Splice(parts)
extraits.set_output()
EOF

  # Extraits débruités, seulement s'il faut chercher le CRF
  if [[ -z $crf_force && -z $crf_repris ]]; then
    extraits=$workdir/extraits.mkv
    if [[ ! -f $workdir/extraits.ok ]]; then
      echo ">> Débruitage des extraits pour la recherche du CRF"
      # shellcheck disable=SC2016  # $1, $2… sont lus par le bash -c, pas ici
      "${launcher[@]}" bash -c 'set -o pipefail
        vspipe -c y4m "$1" - |
          ffmpeg -v error -stats -y -f yuv4mpegpipe -i - -c:v ffv1 -level 3 -slices 16 -g 1 "${@:3}" "$2"' \
        _ "$workdir/extraits.vpy" "$extraits" "${ff_coul[@]}"
      touch "$workdir/extraits.ok"
    fi
    search_input=$extraits
    sample_args=(--sample-duration 0s)   # extraits encodés en entier, sans nouvel échantillonnage
  fi
fi

# --- Choix du CRF -----------------------------------------------------------------
# Pour aller vite, on ne cherche une valeur exacte que là où la règle en a
# besoin ; ailleurs, on se contente de savoir de quel côté d'un seuil on est.
# Les échantillons déjà encodés sont réutilisés grâce au cache d'ab-av1.
# Les CRF avancent par pas de 0,25 : « > B » veut dire B+0,25 ou plus,
# « < B » veut dire B-0,25 ou moins.
if [[ -n $crf_force ]]; then
  crf=$crf_force
  raison="imposé par -crf"
elif [[ -n $crf_repris ]]; then
  crf=$crf_repris
  raison="repris de l'encodage interrompu"
else
  A=$crf_min B=$crf_max
  seuil=$(calc "$B + 4")                                       # 30 par défaut
  milieu=$(awk -v a="$A" -v b="$B" 'BEGIN { printf "%g", int((a + b) / 2 * 4) / 4 }')   # 24 par défaut
  echo ">> Règle : VMAF $vmaf puis $vmaf1, plage CRF $A-$B, seuil $seuil, milieu $milieu"

  # Plage A à B+1 : A suffit comme plancher, et tout résultat au-dessus de B
  # signifie seulement « cV > B ».
  cv=$(crf_search "$vmaf" "$A" "$(calc "$B + 1")")
  if [[ $cv == none ]]; then
    crf=$A
    raison="VMAF $vmaf non atteint même à CRF $A : plancher"
  elif ! superieur "$cv" "$B"; then
    crf=$cv
    raison="c$vmaf = $cv"
  else
    echo ">> c$vmaf > $B : passage au VMAF $vmaf1" >&2
    # cV1 >= B si VMAF(B) > V+1 ; cV1 > B+4 si VMAF(B+4,25) > V+1.
    vb=$(vmaf_a "$B")
    if superieur "$vb" "$vmaf1"; then
      vs=$(vmaf_a "$(calc "$seuil + 0.25")")
      if superieur "$vs" "$vmaf1"; then
        crf=$B
        raison="c$vmaf > $B, c$vmaf1 > $seuil : plafond"
      else
        crf=$milieu
        raison="c$vmaf > $B, $B <= c$vmaf1 <= $seuil : milieu"
      fi
    else
      # cV1 < B : il faut sa valeur exacte, qui prime.
      cv1=$(crf_search "$vmaf1" "$A" "$(calc "$B - 0.25")")
      if [[ $cv1 == none ]]; then
        crf=$A
        raison="c$vmaf > $B, c$vmaf1 < $A : plancher"
      else
        crf=$cv1
        raison="c$vmaf > $B, c$vmaf1 = $cv1"
      fi
    fi
  fi
fi

echo ">> CRF retenu : $crf ($raison)"

# --- Encodage final avec débruitage : av1an, puis remux ----------------------------
if [[ $denoise == 1 ]]; then
  printf '%s\n%s\n' "$empreinte" "$crf" >"$etat"   # pour une éventuelle reprise
  video=$workdir/video.mkv
  if [[ ! -f $workdir/video.ok ]]; then
    # --resume : av1an reprend les morceaux déjà faits, ou part de zéro s'il n'y en a pas
    av1an_args=(-i "$workdir/debruitage.vpy" -o "$video" --temp "$workdir/av1an" --resume -y
                -e svt-av1 --pix-format yuv420p10le -w "$workers"
                -v "$svt_v --crf $crf")
    [[ $grain == 0 ]] || av1an_args+=(--photon-noise "$grain")
    printf '>> av1an'; printf ' %q' "${av1an_args[@]}"; echo
    "${launcher[@]}" av1an "${av1an_args[@]}"
    touch "$workdir/video.ok"
  fi
  echo ">> Ajout de l'audio, des sous-titres et des chapitres de la source"
  ffmpeg -v error -y -i "$video" -i "$src" -map 0:v:0 -map 1 -map -1:v -c copy \
    -map_metadata 1 -map_chapters 1 "$output"
  if [[ $keep == 1 ]]; then
    echo ">> Dossier de travail conservé : $workdir"
  else
    rm -rf -- "$workdir"
  fi
  echo ">> Terminé : $output"
  exit 0
fi

out_args=()
[[ -z $output ]] || out_args=(-o "$output")
args=(encode -i "$src" "${params[@]}" --crf "$crf" "${out_args[@]}" "${extra[@]}")
printf '>> ab-av1'; printf ' %q' "${args[@]}"; echo
"${launcher[@]}" ab-av1 "${args[@]}"

exit
}
