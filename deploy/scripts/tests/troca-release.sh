#!/usr/bin/env bash
# Teste do troca-release.sh (T-035) sem Docker: um compose falso registra as chamadas e o
# /opt/sgi-nv é um diretório temporário. Confere a troca do current, o .env, a recriação dos
# containers, a reexecução da mesma versão, o limite de 3 releases (sem apagar a do current) e
# as recusas (versão inválida, envio ausente, .env ausente). Adaptado do teste do sgi (T-031).
#
#   deploy/scripts/tests/troca-release.sh
set -euo pipefail

SCRIPT=$(cd "$(dirname "$0")/.." && pwd)/troca-release.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

falhas=0
ok() { echo "ok   $*"; }
falha() { echo "FALHA $*"; falhas=$((falhas + 1)); }

cat >"$TMP/compose" <<'FIM'
#!/usr/bin/env bash
echo "$(pwd -P) SGINV_VERSAO=$SGINV_VERSAO $*" >>"$(dirname "$0")/compose.log"
FIM
chmod +x "$TMP/compose"

BASE=$TMP/opt
mkdir -p "$BASE/releases"
echo 'DB_PASSWORD=x' >"$BASE/.env"

envia() { # <versão> <conteúdo>: simula o rsync do publica-sgi-nv.sh
  mkdir -p "$BASE/releases/.$1.parcial/artefatos"
  echo "$2" >"$BASE/releases/.$1.parcial/artefatos/marca"
}
roda() { SGINV_BASE=$BASE COMPOSE=$TMP/compose "$SCRIPT" "$@" 2>&1; }
releases() { (cd "$BASE/releases" && ls -1 --ignore='.*' | sort | tr '\n' ' '); }

echo "== primeira release"
envia aaaaaaa um
if saida=$(roda aaaaaaa); then ok "publica aaaaaaa"; else falha "aaaaaaa: $saida"; fi
[ "$(readlink "$BASE/current")" = releases/aaaaaaa ] && ok "current -> releases/aaaaaaa" || falha "current: $(readlink "$BASE/current")"
[ "$(readlink "$BASE/releases/aaaaaaa/.env")" = "$BASE/.env" ] && ok ".env ligado ao /opt/sgi-nv/.env" || falha ".env"
[ ! -e "$BASE/releases/.aaaaaaa.parcial" ] && ok "sem .parcial sobrando" || falha ".parcial sobrou"
grep -q "releases/aaaaaaa SGINV_VERSAO=aaaaaaa up -d --build --force-recreate$" "$TMP/compose.log" \
  && ok "compose up na pasta da release, com a versão" || falha "compose: $(cat "$TMP/compose.log")"

echo "== mais quatro releases: ficam as 3 últimas"
for v in bbbbbbb ccccccc ddddddd eeeeeee; do
  sleep 1.1   # mtime distinto
  envia $v $v
  roda $v >/dev/null || falha "publica $v"
done
[ "$(releases)" = "ccccccc ddddddd eeeeeee " ] && ok "ficaram ccccccc ddddddd eeeeeee" || falha "releases: $(releases)"
[ "$(readlink "$BASE/current")" = releases/eeeeeee ] && ok "current -> eeeeeee" || falha "current"

echo "== a do current nunca é apagada"
sleep 1.1
envia 4444444 y
SGINV_BASE=$BASE COMPOSE=$TMP/compose MANTER=0 "$SCRIPT" 4444444 >/dev/null
[ "$(releases)" = "4444444 " ] && ok "MANTER=0 apaga todas menos a do current" || falha "releases: $(releases)"

echo "== reexecução da mesma versão substitui a pasta"
sleep 1.1
envia 4444444 nova
roda 4444444 >/dev/null || falha "reexecução"
[ "$(cat "$BASE/releases/4444444/artefatos/marca")" = nova ] && ok "conteúdo novo na release 4444444" || falha "conteúdo antigo"
[ -z "$(cd "$BASE/releases" && ls -A | grep '^\.')" ] && ok "sem .antiga nem .parcial sobrando" || falha "sobras: $(ls -A "$BASE/releases")"

echo "== recusas"
saida=$(roda 'x;rm -rf /') && falha "aceitou versão inválida" || { grep -q 'versão inválida' <<<"$saida" && ok "recusa versão inválida"; }
saida=$(roda 5555555) && falha "aceitou sem envio" || { grep -q 'não existe' <<<"$saida" && ok "recusa sem o .parcial"; }
envia 6666666 z
rm "$BASE/.env"
antes=$(readlink "$BASE/current")
saida=$(roda 6666666) && falha "aceitou sem .env" || { grep -q '.env não existe' <<<"$saida" && ok "recusa sem o .env"; }
[ "$(readlink "$BASE/current")" = "$antes" ] && ok "current intacto depois da recusa" || falha "current mudou"

echo
[ "$falhas" -eq 0 ] && echo "todos os testes passaram" || { echo "$falhas falha(s)"; exit 1; }
