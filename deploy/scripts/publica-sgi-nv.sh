#!/usr/bin/env bash
# Envia uma release montada pelo deploy/monta-release.sh para a sgi-nv e a põe no ar (T-035):
# rsync para /opt/sgi-nv/releases/.<versão>.parcial e, por SSH, o troca-release.sh (troca o
# current, sobe os containers e guarda só as 3 últimas releases). Precisa do túnel de pé.
# Adaptado do deploy/scripts/publica-sgi.sh do sgi (T-031).
#
# Uso: deploy/scripts/publica-sgi-nv.sh <release montada> <versão>
# Variáveis:
#   HOST        destino do SSH (padrão ubuntu@10.0.2.10)
#   SSH_OPCOES  opções do ssh (ex.: -i ~/.ssh/sgi-deploy -o UserKnownHostsFile=...)
#   SGINV_BASE  diretório da SGI.nv na sgi-nv (padrão /opt/sgi-nv)
set -euo pipefail

[ $# -eq 2 ] || { echo "uso: $0 <release montada> <versão>" >&2; exit 64; }
ORIGEM=$1
VERSAO=$2
[ -f "$ORIGEM/docker-compose.yml" ] && [ -d "$ORIGEM/artefatos" ] \
  || { echo "erro: $ORIGEM não parece uma release (falta docker-compose.yml ou artefatos/)" >&2; exit 1; }
[[ $VERSAO =~ ^[0-9a-f]{7,40}$ ]] || { echo "erro: versão inválida: $VERSAO" >&2; exit 64; }
HOST=${HOST:-ubuntu@10.0.2.10}
SSH_OPCOES=${SSH_OPCOES:-}
SGINV_BASE=${SGINV_BASE:-/opt/sgi-nv}
AQUI=$(cd "$(dirname "$0")" && pwd)

log() { echo "[publica $(date -u +%H:%M:%S)] $*"; }

# shellcheck disable=SC2086  # SSH_OPCOES tem várias opções
ssh_() { ssh $SSH_OPCOES "$HOST" "$@"; }

log "enviando $ORIGEM ($(du -sh "$ORIGEM" | cut -f1)) para $HOST:$SGINV_BASE/releases/.$VERSAO.parcial"
rsync -a --delete -e "ssh $SSH_OPCOES" "$ORIGEM/" "$HOST:$SGINV_BASE/releases/.$VERSAO.parcial/"

log "trocando a release na sgi-nv"
ssh_ "SGINV_BASE=$SGINV_BASE bash -s -- $VERSAO" <"$AQUI/troca-release.sh"
