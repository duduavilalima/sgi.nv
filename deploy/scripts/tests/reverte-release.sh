#!/usr/bin/env bash
# Teste do reverte-release.sh (T-035) sem Docker: um compose falso registra as chamadas e o
# /opt/sgi-nv é um diretório temporário com três releases. Confere a reversão para a anterior, a
# volta para a mais recente, que nenhuma release é apagada, e as recusas sem mexer no current
# nem nos containers (versão inexistente, inválida, pasta incompleta, link, .env ausente).
# Adaptado do teste do sgi (T-032).
#
#   deploy/scripts/tests/reverte-release.sh
set -euo pipefail

SCRIPT=$(cd "$(dirname "$0")/.." && pwd)/reverte-release.sh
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
for v in aaaaaaa bbbbbbb ccccccc; do
  mkdir -p "$BASE/releases/$v/artefatos"
  echo "name: sgi-nv" >"$BASE/releases/$v/docker-compose.yml"
  ln -sfn "$BASE/.env" "$BASE/releases/$v/.env"
done
# Datas de publicação: aaaaaaa a mais antiga, ccccccc a mais nova.
touch -d '2026-01-01 10:00' "$BASE/releases/aaaaaaa"
touch -d '2026-01-02 10:00' "$BASE/releases/bbbbbbb"
touch -d '2026-01-03 10:00' "$BASE/releases/ccccccc"
ln -sfn releases/ccccccc "$BASE/current"

roda() { SGINV_BASE=$BASE COMPOSE=$TMP/compose "$SCRIPT" "$@" 2>&1; }
atual() { readlink "$BASE/current"; }
chamadas() { [ -f "$TMP/compose.log" ] && wc -l <"$TMP/compose.log" || echo 0; }
releases() { (cd "$BASE/releases" && ls -1 | sort | tr '\n' ' '); }
ordem() { (cd "$BASE/releases" && ls -1t | tr '\n' ' '); }

echo "== reverte para a anterior e volta para a mais recente"
if saida=$(roda bbbbbbb); then ok "reverte para bbbbbbb"; else falha "reverter: $saida"; fi
[ "$(atual)" = releases/bbbbbbb ] && ok "current -> releases/bbbbbbb" || falha "current: $(atual)"
grep -q 'current antes: releases/ccccccc' <<<"$saida" && ok "registra o current anterior" || falha "log: $saida"
tail -1 "$TMP/compose.log" | grep -q "releases/bbbbbbb SGINV_VERSAO=bbbbbbb up -d --build$" \
  && ok "compose up na pasta da bbbbbbb, com a versão" || falha "compose: $(tail -1 "$TMP/compose.log")"
# Achado na AWS (T-032, no sgi): o link do .env mudava o mtime e a revertida virava a "mais nova".
[ "$(ordem)" = "ccccccc bbbbbbb aaaaaaa " ] && ok "a reversão não muda a ordem de publicação" || falha "ordem: $(ordem)"
[ "$(stat -c %Y "$BASE/releases/bbbbbbb")" = "$(date -d '2026-01-02 10:00' +%s)" ] \
  && ok "mtime da bbbbbbb preservado" || falha "mtime: $(stat -c %y "$BASE/releases/bbbbbbb")"
rm "$BASE/releases/aaaaaaa/.env"   # release sem o link: a reversão o cria e o mtime continua
touch -d '2026-01-01 10:00' "$BASE/releases/aaaaaaa"
roda aaaaaaa >/dev/null || falha "reverter para aaaaaaa"
[ "$(ordem)" = "ccccccc bbbbbbb aaaaaaa " ] && ok "criar o link do .env também preserva a ordem" || falha "ordem: $(ordem)"
roda ccccccc >/dev/null || falha "voltar"
[ "$(atual)" = releases/ccccccc ] && ok "volta: current -> releases/ccccccc" || falha "current: $(atual)"
[ "$(releases)" = "aaaaaaa bbbbbbb ccccccc " ] && ok "nenhuma release apagada" || falha "releases: $(releases)"

echo "== recusas sem mexer no current nem nos containers"
recusa() { # <descrição> <trecho esperado> <versão>
  local antes_c antes_n saida
  antes_c=$(atual) antes_n=$(chamadas)
  if saida=$(roda "$3"); then falha "$1: aceitou"; return; fi
  grep -q "$2" <<<"$saida" && ok "$1" || falha "$1: $saida"
  [ "$(atual)" = "$antes_c" ] && [ "$(chamadas)" = "$antes_n" ] || falha "$1: mexeu no current ou no compose"
}
recusa "versão inexistente, com a lista das guardadas" "não está guardada.*guardadas: .*aaaaaaa" ddddddd
recusa "versão inválida" "versão inválida" 'ccccccc;reboot'
recusa "pasta oculta (.parcial) não conta como versão" "versão inválida" .ccccccc.parcial
mkdir -p "$BASE/releases/eeeeeee"
recusa "pasta sem docker-compose.yml" "não está guardada" eeeeeee
ln -s ccccccc "$BASE/releases/fffffff"
recusa "link em releases/ não conta como versão" "não está guardada" fffffff
rm "$BASE/.env"
recusa ".env ausente" ".env não existe" bbbbbbb

echo
[ "$falhas" -eq 0 ] && echo "todos os testes passaram" || { echo "$falhas falha(s)"; exit 1; }
