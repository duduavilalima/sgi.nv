#!/usr/bin/env bash
# Teste do publica-sgi-nv.sh (T-035) sem rede nem Docker: ssh e rsync falsos no PATH rodam tudo
# localmente (o "host" é ignorado), e um compose falso registra as chamadas. Confere que a release
# chega em releases/<versão>/ pelo .parcial, que o troca-release.sh roda com o SGINV_BASE e a
# versão, que as opções do ssh chegam aos dois comandos, e as recusas (release incompleta, versão
# inválida) antes de qualquer envio.
#
#   deploy/scripts/tests/publica-sgi-nv.sh
set -euo pipefail

SCRIPT=$(cd "$(dirname "$0")/.." && pwd)/publica-sgi-nv.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

falhas=0
ok() { echo "ok   $*"; }
falha() { echo "FALHA $*"; falhas=$((falhas + 1)); }

mkdir -p "$TMP/bin"
# ssh falso: ignora as opções até o host (user@host) e roda o comando aqui, com a mesma entrada.
cat >"$TMP/bin/ssh" <<'FIM'
#!/usr/bin/env bash
echo "ssh $*" >>"$(dirname "$0")/../chamadas.log"
while [ $# -gt 0 ] && [[ $1 != *@* ]]; do shift; done
shift
exec bash -c "$*"
FIM
# rsync falso: copia a origem para o destino sem o "host:".
cat >"$TMP/bin/rsync" <<'FIM'
#!/usr/bin/env bash
echo "rsync $*" >>"$(dirname "$0")/../chamadas.log"
args=("$@")
origem=${args[-2]} destino=${args[-1]#*:}
mkdir -p "$destino"
cp -a "$origem/." "$destino/"
FIM
cat >"$TMP/compose" <<'FIM'
#!/usr/bin/env bash
echo "$(pwd -P) SGINV_VERSAO=$SGINV_VERSAO $*" >>"$(dirname "$0")/compose.log"
FIM
chmod +x "$TMP/bin/ssh" "$TMP/bin/rsync" "$TMP/compose"

BASE=$TMP/opt
mkdir -p "$BASE/releases"
echo 'DB_PASSWORD=x' >"$BASE/.env"

REL=$TMP/release
mkdir -p "$REL/artefatos" "$REL/frontend" "$REL/jobs"
echo "name: sgi-nv" >"$REL/docker-compose.yml"
echo war >"$REL/artefatos/frontend.war"

roda() {
  PATH=$TMP/bin:$PATH SGINV_BASE=$BASE SSH_OPCOES="-i /chave -o StrictHostKeyChecking=yes" \
    COMPOSE=$TMP/compose "$SCRIPT" "$@" 2>&1
}

echo "== publica uma release"
if saida=$(roda "$REL" abcdef1); then ok "publica abcdef1"; else falha "publicar: $saida"; fi
[ "$(readlink "$BASE/current")" = releases/abcdef1 ] && ok "current -> releases/abcdef1" || falha "current: $(readlink "$BASE/current" || true)"
[ "$(cat "$BASE/releases/abcdef1/artefatos/frontend.war" 2>/dev/null)" = war ] && ok "artefatos na release" || falha "artefatos"
[ ! -e "$BASE/releases/.abcdef1.parcial" ] && ok "sem .parcial sobrando" || falha ".parcial sobrou"
grep -q "^rsync .*-e ssh -i /chave -o StrictHostKeyChecking=yes .*ubuntu@10.0.2.10:$BASE/releases/.abcdef1.parcial/$" "$TMP/chamadas.log" \
  && ok "rsync para o .parcial na sgi-nv, com as opções do ssh" || falha "rsync: $(grep rsync "$TMP/chamadas.log")"
grep -q "^ssh -i /chave -o StrictHostKeyChecking=yes ubuntu@10.0.2.10 SGINV_BASE=$BASE bash -s -- abcdef1$" "$TMP/chamadas.log" \
  && ok "troca-release.sh na sgi-nv, com SGINV_BASE e a versão" || falha "ssh: $(grep '^ssh' "$TMP/chamadas.log")"
grep -q "releases/abcdef1 SGINV_VERSAO=abcdef1 up -d --build --force-recreate$" "$TMP/compose.log" \
  && ok "compose up com a versão" || falha "compose: $(cat "$TMP/compose.log")"

echo "== recusas antes de qualquer envio"
: >"$TMP/chamadas.log"
mkdir -p "$TMP/incompleta/artefatos"
saida=$(roda "$TMP/incompleta" abcdef2) && falha "aceitou release sem docker-compose.yml" \
  || { grep -q 'não parece uma release' <<<"$saida" && ok "recusa release sem docker-compose.yml"; }
saida=$(roda "$REL" 'abc;reboot') && falha "aceitou versão inválida" \
  || { grep -q 'versão inválida' <<<"$saida" && ok "recusa versão inválida"; }
saida=$(roda "$REL") && falha "aceitou sem a versão" || ok "recusa sem a versão"
[ ! -s "$TMP/chamadas.log" ] && ok "nenhum ssh nem rsync nas recusas" || falha "chamadas: $(cat "$TMP/chamadas.log")"

echo
[ "$falhas" -eq 0 ] && echo "todos os testes passaram" || { echo "$falhas falha(s)"; exit 1; }
