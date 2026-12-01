#!/usr/bin/env bash
# Roda NA sgi-nv (o workflow de reversão o manda por SSH): aponta o current para uma release já
# guardada e sobe os containers dela (T-035, Spec §6 passo 7). Não envia nem apaga releases.
# Uma versão que não existe é recusada antes de qualquer mudança, com a lista das guardadas.
# Adaptado do deploy/scripts/reverte-release.sh do sgi (T-032): /opt/sgi-nv e SGINV_VERSAO.
#
# Uso: reverte-release.sh <versão>     (nome de uma pasta em releases/, 7 a 40 hexadecimais)
# Variáveis:
#   SGINV_BASE  diretório da SGI.nv (padrão /opt/sgi-nv)
#   COMPOSE     comando do Docker Compose (padrão: docker compose)
set -euo pipefail

[ $# -eq 1 ] || { echo "uso: $0 <versão>" >&2; exit 64; }
VERSAO=$1
BASE=${SGINV_BASE:-/opt/sgi-nv}
COMPOSE=${COMPOSE:-docker compose}
REL=$BASE/releases

log() { echo "[reverte $(date -u +%H:%M:%S)] $*"; }
guardadas() { (cd "$REL" && ls -1t --ignore='.*' | tr '\n' ' '); }

[[ $VERSAO =~ ^[0-9a-f]{7,40}$ ]] || { echo "erro: versão inválida: $VERSAO" >&2; exit 64; }
if [ ! -d "$REL/$VERSAO" ] || [ -L "$REL/$VERSAO" ] || [ ! -f "$REL/$VERSAO/docker-compose.yml" ]; then
  echo "erro: a versão $VERSAO não está guardada na sgi-nv; guardadas: $(guardadas)" >&2
  exit 1
fi
[ -f "$BASE/.env" ] || { echo "erro: $BASE/.env não existe (sgi-nv-env, runbook)" >&2; exit 1; }

antes=$(readlink "$BASE/current" || echo nenhum)
log "current antes: $antes"
# O troca-release.sh guarda as releases pela data da publicação (mtime da pasta). Refazer o link
# do .env muda esse mtime: sem devolvê-lo, a revertida passaria a contar como a mais nova, e o
# próximo deploy apagaria uma release mais nova que ela.
mtime=$(stat -c %Y "$REL/$VERSAO")
ln -sfn "$BASE/.env" "$REL/$VERSAO/.env"
touch -d "@$mtime" "$REL/$VERSAO"
ln -sfn "releases/$VERSAO" "$BASE/current"
log "current agora: releases/$VERSAO"

# Outra release muda as imagens e os volumes: o compose recria os containers sozinho. As imagens
# da versão costumam já existir; o --build só as refaz se tiverem sido apagadas.
(cd "$BASE/current" && SGINV_VERSAO=$VERSAO $COMPOSE up -d --build)
log "containers no ar com a versão $VERSAO; guardadas: $(guardadas)"
