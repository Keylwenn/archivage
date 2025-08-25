#!/bin/bash

# ============================================================
# Nom du script      : script_base.sh
# License            : - CC BY-NC (Attribution – Pas d’Utilisation Commerciale)
#                    : - Voir https://creativecommons.org/licenses/by-nc/4.0/
#                    : - Le code source de ce script est disponible sur GitHub https://github.com/Keylwenn
#                    : - Vous êtes libre de le modifier et de l’adapter à vos besoins
#                    : - Vous n’êtes pas autorisé à utiliser ce script à des fins commerciales
#                    : - Aucune garantie n’est fournie, utilisez à vos risques et périls
#                    : - Merci de laisser ce commentaire intact
#                    : - Si vous souhaitez contribuer, n’hésitez pas à me contacter
# ============================================================
# Auteur             : Julien C
# Contact            : keylwenn@outlook.com
# Date de création   : 24/08/2025
# Version            : 1.0
# Description        : Script de sauvegarde avec options avancées
# Usage              : ./sauvegarde.sh [option]
# Options :
#  -s  Répertoire ou fichier à sauvegarder (obligatoire)
#  -d  Répertoire de destination (obligatoire)
#  -n  Préfixe du nom de l’archive (obligatoire)
#  -D  Dry-run (simule sans créer)
#  -E  Chiffrer l’archive avec GPG
#  -m  Destinataire pour notification email (ex: admin\@example.com)
#  -h  Afficher cette aide
# Example d’utilisation : ./sauvegarde.sh -s /home/user/documents -d /backup -n sauvegarde_docs
# ============================================================

# Active des options strictes pour sécuriser le script :
# -e : arrête le script si une commande échoue
# -u : génère une erreur si une variable non initialisée est utilisée
# -o pipefail : le pipeline échoue si une commande échoue
set -euo pipefail

# Force la localisation en français
export LANG=fr_FR.UTF-8

# Définition des couleurs ANSI pour les messages
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration de l'horodatage
get_date () {
    date +"%Y%m%d"
}
get_time () {
    date +"%H%M%S"
}
timestamp() {
    echo "$(get_date)_$(get_time)"
}

# Déclaration des variables globales
SCRIPT_NAME="$(basename "$0" .sh)"
LOG_DIR="/var/log/${SCRIPT_NAME}/"
# Crée le répertoire de logs s’il n’existe pas
mkdir -p "$LOG_DIR"
LOG_FILE="${LOG_DIR}/${SCRIPT_NAME}_$(get_date).log"
LOG_LEVEL="DEBUG"            # DEBUG, INFO, WARN, ERROR
MAX_DAYS=30                  # Nombre de jours à conserver les logs
DRY_RUN=false
ENCRYPT=false
MAILTO=""                    # Exemple : "admin@example.com"
GPG_PASSPHRASE="${GPG_PASSPHRASE:-}"

# Affichage de l’aide
helper() {
  cat << EOF

Usage   : $SCRIPT_NAME.sh -s <source> -d <destination> -n <backup_name> [options]
Options :
  -s  Répertoire ou fichier à sauvegarder (obligatoire)
  -d  Répertoire de destination (obligatoire)
  -n  Préfixe du nom de l’archive (obligatoire)
  -D  Dry-run (simule sans créer)
  -E  Chiffrer l’archive avec GPG
  -m  Destinataire pour notification email (ex: admin\@example.com)
  -h  Afficher cette aide

EOF
  exit 1
}

# Gestion des logs
_log() {
  local level="$1"; shift
  local ts
  ts="$(timestamp '-')"
  
  # Déterminer si on doit afficher selon LOG_LEVEL
  local levels=(DEBUG INFO WARN ERROR)
  local -A colors=([DEBUG]=$BLUE [INFO]=$GREEN [WARN]=$YELLOW [ERROR]=$RED)
  local -A icon=(
    [DEBUG]="🔍"
    [INFO]="✅"
    [WARN]="⚠️"
    [ERROR]="❌"
  )
  local idx_msg idx_cfg
  for i in "${!levels[@]}"; do
    [[ "${levels[$i]}" == "$level" ]] && idx_msg=$i
    [[ "${levels[$i]}" == "$LOG_LEVEL" ]] && idx_cfg=$i
  done
  (( idx_msg < idx_cfg )) && return

  local color="${colors[$level]:-$NC}"
  local icon_val="${icon[$level]:-}"
  local line="${ts} - ${icon_val} - ${level} : $*"

  # Affiche et ajoute au log
  printf '%b%s%b\n' "$color" "$line" "$NC" | tee -a "$LOG_FILE"
}

log_debug() { _log "DEBUG" "$*"; }
log_info()  { _log "INFO"  "$*"; }
log_warn()  { _log "WARN"  "$*"; }
log_error() { _log "ERROR" "$*"; }

# Gestion des erreurs et sortie
# En cas d'erreur, affiche la ligne et quitte
on_error() {
  log_error "Échec du script à la ligne ${LINENO}."
  exit 1
}
# En cas de sortie normale, affiche le pied de page et envoie une notification si configurée
on_exit() {
  if [[ $? -eq 0 ]]; then
    script_footer
    #send_notification
  fi
}
trap on_error ERR
trap on_exit EXIT

# Geston des options
parse_options() {
  SOURCE=""; DESTINATION=""; BACKUP_NAME=""

  while getopts ":s:d:n:DEm:h" opt; do
    case "$opt" in
      s) SOURCE="$OPTARG"       ;;
      d) DESTINATION="$OPTARG"  ;;
      n) BACKUP_NAME="$OPTARG"  ;;
      D) DRY_RUN=true          ;;
      E) ENCRYPT=true          ;;
      m) MAILTO="$OPTARG"      ;;
      h) afficher_aide         ;;
      \?) log_error "Option invalide: -$OPTARG"; afficher_aide ;;
      :) log_warn "Option -$OPTARG requiert un argument"; afficher_aide ;;
    esac
  done
  shift $((OPTIND -1))
}

# En-tête du script
script_header() {
  local ts
  ts="$(timestamp)"
  log_debug "=============================="
  log_debug "🚀 Début d'exécution du script"
  log_debug "👤 Utilisateur : $(whoami)"
  log_debug "=============================="
}

# Validation des paramètres obligatoires
validate_params() {
  if [[ -z "$SOURCE" || -z "$DESTINATION" || -z "$BACKUP_NAME" ]]; then
    log_error "Les options -s, -d et -n sont obligatoires."
    helper
  fi

  if [[ ! -e "$SOURCE" ]]; then
    log_error "Source introuvable: '$SOURCE'"
    exit 1
  fi

  if [[ ! -d "$DESTINATION" ]]; then
    log_warn "Destination inexistante, création: '$DESTINATION'"
    mkdir -p "$DESTINATION"
    log_info "Destination créée: '$DESTINATION'"
  fi
}

# Vérification préalables
verify_log_dir() {
  if [[ ! -d "$LOG_DIR" || ! -r "$LOG_DIR" || ! -w "$LOG_DIR" ]]; then
    log_error "Pas de droits sur le répertoire de logs: '$LOG_DIR'"
    exit 1
  fi
  log_info "Répertoire de logs OK: '$LOG_DIR'"
}

verify_source() {
  if [[ ! -r "$SOURCE" ]]; then
    log_error "Pas de droit de lecture sur la source: '$SOURCE'"
    exit 1
  fi
  log_info "Source prête: '$SOURCE'"
}

verify_destination() {
  if [[ ! -r "$DESTINATION" || ! -w "$DESTINATION" ]]; then
    log_error "Pas de droits sur la destination: '$DESTINATION'"
    exit 1
  fi
  log_info "Destination prête: '$DESTINATION'"
}
# Prend une unité de calcul Kbit/Mbit/Gbit > 1024 et retourne une chaîne lisible
# human_readable_bits : convertit un nombre de bits en Kbit, Mbit, Gbit ou Tbit
# avec virgule comme séparateur décimal et 2 décimales
human_readable_bytes() {
  local bytes=$1
  local value unit

  if (( bytes >= 1024**4 )); then
    value=$(awk -v v="$bytes" 'BEGIN { printf "%.2f", v/(1024**4) }')
    unit="TB"
  elif (( bytes >= 1024**3 )); then
    value=$(awk -v v="$bytes" 'BEGIN { printf "%.2f", v/(1024**3) }')
    unit="GB"
  elif (( bytes >= 1024**2 )); then
    value=$(awk -v v="$bytes" 'BEGIN { printf "%.2f", v/(1024**2) }')
    unit="MB"
  elif (( bytes >= 1024 )); then
    value=$(awk -v v="$bytes" 'BEGIN { printf "%.2f", v/1024 }')
    unit="KB"
  else
    value=$(awk -v v="$bytes" 'BEGIN { printf "%.2f", v }')
    unit="B"
  fi

  # remplacer le point par une virgule
  echo "${value//./,}${unit}"
}

# Vérification de l’espace disque
verify_space_bytes() {
  local required_bytes available_bytes

  # 1. Récupérer les besoins et la dispo en octets
  required_bytes=$(du -sb "$SOURCE" | cut -f1)
  available_bytes=$(df -B1 --output=avail "$DESTINATION" | tail -n1)

  # 2. Affichage lisible en B/KB/MB/GB/TB
  log_info "Requis  : $(human_readable_bytes "$required_bytes")"
  log_info "Dispo   : $(human_readable_bytes "$available_bytes")"

  # 3. Vérification en octets
  if (( available_bytes < required_bytes )); then
    log_error "Espace insuffisant."
    exit 1
  fi

  log_info "Espace suffisant."
}

#Création de l'archive
create_archive() {
  local archive_creation
  archive_creation="${DESTINATION}/${BACKUP_NAME}_$(timestamp).tar.gz"

  if [[ "$DRY_RUN" == true ]]; then
    log_info "[DRY-RUN] Création simulée: $archive_creation"
    return
  fi

  log_info "Création de l’archive: '$archive_creation'"

  tar --preserve-permissions \
    --transform 's,^/,,' \
    -czf "$archive_creation" "$SOURCE" 2> >(grep -v "Removing leading '/' from member names" >&2)

  log_info "Archive OK: '$archive_creation'"

  if [[ "$ENCRYPT" == true ]]; then
    log_info "Chiffrement GPG de l’archive"
    echo "$GPG_PASSPHRASE" | gpg --batch --yes --passphrase-fd 0 \
      --symmetric --cipher-algo AES256 "$archive"
    log_info "Archive chiffrée: '${archive}.gpg'"
    rm -f "$archive"
    archive="${archive}.gpg"
  fi
}

# Vérification de l’archive
verify_archive() {
  local archive_created
  archive_created="${DESTINATION}/${BACKUP_NAME}_$(timestamp).tar.gz"
  [[ "$ENCRYPT" == true ]] && archive_created="${archive_created}.gpg"

  if [[ "$DRY_RUN" == true ]]; then
    log_info "[DRY-RUN] Vérification simulée: $archive_created"
    return
  fi

  log_info "Vérification de l’intégrité de l’archive: '$archive_created'"

  if [[ "$ENCRYPT" == true ]]; then
    log_info "Déchiffrement temporaire pour vérification"
    gpg --quiet --batch --yes --passphrase "$GPG_PASSPHRASE" \
      --decrypt "$archive_created" > "${archive_created%.gpg}.tmp.tar.gz"

    if tar -tzf "${archive_created%.gpg}.tmp.tar.gz" &>/dev/null; then
      log_info "Archive chiffrée valide"
      rm -f "${archive_created%.gpg}.tmp.tar.gz"
    else
      log_error "Archive chiffrée corrompue ou mot de passe incorrect"
      return 1
    fi
  else
    if tar -tzf "$archive_created" &>/dev/null; then
      log_info "Archive valide"
    else
      log_error "Archive corrompue"
      return 1
    fi
  fi
}

# Purge des anciennes archives et des vieux logs
purge_archives() {
  local pat="${BACKUP_NAME}_*.tar.gz"
  local cnt
  log_info "Purge des archives >${MAX_DAYS}j"
  cnt=$(find "$DESTINATION" -maxdepth 1 -type f -name "$pat" -mtime +$MAX_DAYS -print -delete | wc -l)
  (( cnt > 0 )) && log_debug "Archives supprimées: $cnt fichier(s)" || log_warn "Aucune archive à purger"
}
purge_logs() {
  local pat="${SCRIPT_NAME}_*.log"
  local cnt
  log_info "Purge des logs >${MAX_DAYS}j"
  cnt=$(find "$LOG_DIR" -maxdepth 1 -type f -name "$pat" -mtime +$MAX_DAYS -print -delete | wc -l)
  (( cnt > 0 )) && log_debug "Logs supprimés: $cnt fichier(s)" || log_warn "Aucun log à purger"
}

# Comptage des archives et des logs
count_archives() {
  local pat="${BACKUP_NAME}_*.tar.gz"
  local cnt
  log_info "Comptage des archives"
  cnt=$(find "$DESTINATION" -maxdepth 1 -type f -name "$pat" | wc -l)
  (( cnt > 0 )) && log_debug "Nombre d'archives: $cnt fichier(s)" || log_warn "Aucune archive présente"
}
count_logs() {
  local pat="${SCRIPT_NAME}_*.log"
  local cnt
  log_info "Comptage des logs"
  cnt=$(find "$LOG_DIR" -maxdepth 1 -type f -name "$pat" | wc -l)
  (( cnt > 0 )) && log_debug "Nombre de logs: $cnt fichier(s)" || log_warn "Aucun log trouvé"
}

# Pied de page du script
script_footer() {
  local ts
  ts="$(timestamp)"
  log_debug "=============================="
  log_debug "✅ Fin d'exécution du script"
  log_debug "=============================="
  return 0
}

# Envoi de notification par email
# Nécessite la commande mail (ex: apt install mailutils)
# Configurez le serveur SMTP si besoin (ex: ssmtp, msmtp)
send_notification() {
  if [[ -n "$MAILTO" && "$DRY_RUN" == false ]]; then
    local subject="Backup $BACKUP_NAME terminé"
    local body="Le backup de '$SOURCE' vers '$DESTINATION' s'est terminé avec succès."
    echo -e "$body\n\nLogs:\n$(tail -n 20 "$LOG_FILE")" | mail -s "$subject" "$MAILTO"
    log_info "Notification envoyée à $MAILTO"
  fi
  else
  script_footer
  
}


# Fonction principale
main() {
  script_header
  parse_options "$@"
  validate_params
  verify_log_dir
  verify_source
  verify_destination
  verify_space_bytes
  create_archive
  verify_archive
  purge_archives
  purge_logs
  count_archives
  count_logs
  send_notification

}

# Exécution du script
main "$@"