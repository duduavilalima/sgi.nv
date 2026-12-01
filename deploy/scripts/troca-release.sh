#!/usr/bin/env bash
# Roda NA sgi-nv (o publica-sgi-nv.sh o manda por SSH): põe no ar a release enviada para
# releases/.<versão>.parcial, troca o current, sobe os containers e guarda só as últimas
# MANTER releases (T-035, Spec §6). A release do current nunca é apagada.
# Adaptado do deploy/scripts/troca-release.sh do sgi (T-031): /opt/sgi-nv e SGINV_VERSAO.
#
# Uso: troca-release.sh <versão>     (SHA do commit, 7 a 40 caracteres hexadecimais)
# Variáveis:
#   SGINV_BASE  diretório da SGI.nv (padrão /opt/sgi-nv): .env, releases/ e current
#   MANTER      quantas releases guardar (padrão 3)
#   COMPOSE     comando do Docker Compose (padrão: docker compose)
set -euo pipefail

[ $# -eq 1 ] || { echo "uso: $0 <versão>" >&2; exit 64; }
VERSAO=$1
[[ $VERSAO =~ ^[0-9a-f]{7,40}$ ]] || { echo "erro: versão inválida: $VERSAO" >&2; exit 64; }
BASE=${SGINV_BASE:-/opt/sgi-nv}
MANTER=${MANTER:-3}
COMPOSE=${COMPOSE:-docker compose}
REL=$BASE/releases
NOVA=$REL/.$VERSAO.parcial

log() { echo "[troca $(date -u +%H:%M:%S)] $*"; }

[ -d "$NOVA" ] || { echo "erro: $NOVA não existe (o envio falhou?)" >&2; exit 1; }
[ -f "$BASE/.env" ] || { echo "erro: $BASE/.env não existe (sgi-nv-env, runbook)" >&2; exit 1; }

# Mesma versão de novo (reexecução do workflow): a nova substitui a antiga inteira.
if [ -e "$REL/$VERSAO" ]; then
  rm -rf "$REL/.$VERSAO.antiga"
  mv "$REL/$VERSAO" "$REL/.$VERSAO.antiga"
fi
mv "$NOVA" "$REL/$VERSAO"
rm -rf "$REL/.$VERSAO.antiga"
touch "$REL/$VERSAO"   # a ordem das releases é a da publicação (mtime)

ln -sfn "$BASE/.env" "$REL/$VERSAO/.env"
ln -sfn "releases/$VERSAO" "$BASE/current"
log "current -> releases/$VERSAO"

# --force-recreate: numa reexecução da mesma versão, o compose veria a mesma configuração e
# manteria os containers com o WAR e o jar da pasta substituída.
(cd "$BASE/current" && SGINV_VERSAO=$VERSAO $COMPOSE up -d --build --force-recreate)
log "containers recriados com a versão $VERSAO"

# Guarda as MANTER mais recentes; a do current fica sempre.
atual=$(basename "$(readlink "$BASE/current")")
n=0
while IFS= read -r r; do
  n=$((n + 1))
  if [ "$n" -gt "$MANTER" ] && [ "$r" != "$atual" ]; then
    rm -rf "${REL:?}/$r"
    log "release apagada: $r"
  fi
done < <(cd "$REL" && ls -1t --ignore='.*')
log "releases: $(cd "$REL" && ls -1t --ignore='.*' | tr '\n' ' ')"
