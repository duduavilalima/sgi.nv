#!/usr/bin/env bash
# Teste do trava.sh (T-055) sem AWS: um aws falso guarda a trava num arquivo e avalia a condição da
# escrita como o DynamoDB (livre, vencida ou do mesmo dono). Confere a aquisição, a espera com quem
# está com a trava no log, a desistência no prazo, a trava vencida, a liberação só pelo dono e os
# erros que não são de condição.
#
#   deploy/scripts/tests/trava.sh
set -euo pipefail

SCRIPT=$(cd "$(dirname "$0")/.." && pwd)/trava.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

falhas=0
ok() { echo "ok   $*"; }
falha() { echo "FALHA $*"; falhas=$((falhas + 1)); }

# aws falso. A trava fica em $TMP/item: dono, inicio, expira e url separados por tabulação.
# FALSO_ERRO=<código> faz o put-item e o delete-item falharem com esse erro;
# FALSO_LIBERA_APOS=<n> apaga a trava no n-ésimo get-item (o outro dono terminou).
cat >"$TMP/aws" <<'FIM'
#!/usr/bin/env bash
D=$(dirname "$0")
echo "$*" >>"$D/chamadas.log"
opcao() { local nome=$1; shift; while [ $# -gt 0 ]; do [ "$1" = "$nome" ] && { echo "$2"; return; }; shift; done; }
campo() { sed -n "s/.*\"$1\":{\"[SN]\":\"\([^\"]*\)\"}.*/\1/p" <<<"$2"; }
falha_condicao() { echo "An error occurred (ConditionalCheckFailedException) when calling the $1 operation: The conditional request failed" >&2; exit 254; }
[ "$1" = dynamodb ] || exit 1
[ "$(opcao --table-name "$@")" = sgi-trava-teste ] || { echo "tabela errada" >&2; exit 255; }
case "$2" in
  put-item)
    [ -z "${FALSO_ERRO:-}" ] || { echo "An error occurred ($FALSO_ERRO) when calling the PutItem operation" >&2; exit 254; }
    item=$(opcao --item "$@") valores=$(opcao --expression-attribute-values "$@")
    echo "$item" >>"$D/itens.log"
    if [ -f "$D/item" ]; then
      IFS=$'\t' read -r dono _ expira _ <"$D/item"
      [ "$expira" -lt "$(campo :agora "$valores")" ] || [ "$dono" = "$(campo :dono "$valores")" ] || falha_condicao PutItem
    fi
    printf '%s\t%s\t%s\t%s\n' "$(campo dono "$item")" "$(campo inicio "$item")" "$(campo expira "$item")" "$(campo url "$item")" >"$D/item" ;;
  get-item)
    n=$(( $(cat "$D/gets" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$D/gets"
    [ "${FALSO_LIBERA_APOS:-0}" != "$n" ] || rm -f "$D/item"
    if [ -f "$D/item" ]; then cat "$D/item"; else echo None; fi ;;
  delete-item)
    [ -z "${FALSO_ERRO:-}" ] || { echo "An error occurred ($FALSO_ERRO) when calling the DeleteItem operation" >&2; exit 254; }
    [ -f "$D/item" ] || falha_condicao DeleteItem
    IFS=$'\t' read -r dono _ <"$D/item"
    [ "$dono" = "$(campo :dono "$(opcao --expression-attribute-values "$@")")" ] || falha_condicao DeleteItem
    rm -f "$D/item" ;;
esac
FIM
chmod +x "$TMP/aws"

limpa() { rm -f "$TMP/item" "$TMP/gets" "$TMP/chamadas.log" "$TMP/itens.log"; }
ocupa() { printf '%s\t2026-12-02T10:00:00Z\t%s\thttps://github.com/x/y/actions/runs/1\n' "$1" "$2" >"$TMP/item"; }
roda() { # <dono> <ação> [VAR=valor...]
  local dono=$1 acao=$2; shift 2
  env AMBIENTE=teste AWS="$TMP/aws" ESPERA_CMD=true TRAVA_DONO="$dono" TRAVA_ESPERA=60 TRAVA_INTERVALO=15 \
    GITHUB_REPOSITORY='dono/sgi' GITHUB_WORKFLOW='Desligar ambiente' GITHUB_RUN_ID=42 GITHUB_SERVER_URL=https://github.com \
    "$@" "$SCRIPT" "$acao" 2>&1
}
agora=$(date -u +%s)

echo "== livre: adquire na primeira tentativa, com prazo e dados da execução"
limpa
if saida=$(roda A adquire TRAVA_PRAZO=1800); then ok "adquire"; else falha "adquirir livre: $saida"; fi
IFS=$'\t' read -r dono _ expira url <"$TMP/item"
[ "$dono" = A ] && ok "grava o dono" || falha "dono: $dono"
[ $(( expira - agora )) -ge 1800 ] && [ $(( expira - agora )) -le 1810 ] && ok "vence em TRAVA_PRAZO" || falha "expira: $expira"
[ "$url" = https://github.com/dono/sgi/actions/runs/42 ] && ok "grava o link da execução" || falha "url: $url"
python3 -c 'import json,sys; [json.loads(l) for l in open(sys.argv[1])]' "$TMP/itens.log" \
  && ok "item é JSON válido" || falha "item inválido: $(cat "$TMP/itens.log")"
grep -q 'workflow":{"S":"Desligar ambiente"}' "$TMP/itens.log" && ok "grava o workflow" || falha "workflow"

echo "== JSON com aspas e barra invertida no nome"
limpa
roda 'X "aspas" \barra' adquire >/dev/null || falha "adquirir com aspas"
python3 -c 'import json,sys; d=json.loads(open(sys.argv[1]).readline()); assert d["dono"]["S"] == "X \"aspas\" \\barra", d' "$TMP/itens.log" \
  && ok "escapa aspas e barra invertida" || falha "escape: $(cat "$TMP/itens.log")"

echo "== mesma execução adquire de novo sem esperar"
limpa; ocupa A $(( agora + 600 ))
roda A adquire >/dev/null && ok "reentrante" || falha "não readquiriu a própria trava"

echo "== ocupada: espera, mostra quem está com ela e adquire quando o outro libera"
limpa; ocupa B $(( agora + 600 ))
if saida=$(roda A adquire FALSO_LIBERA_APOS=2); then ok "adquire depois da liberação"; else falha "esperar: $saida"; fi
grep -q 'ocupada (com B desde 2026-12-02T10:00:00Z' <<<"$saida" && ok "log mostra o dono" || falha "log: $saida"
grep -q 'https://github.com/x/y/actions/runs/1' <<<"$saida" && ok "log mostra o link" || falha "log sem link"
[ "$(grep -c put-item "$TMP/chamadas.log")" -eq 3 ] && ok "três tentativas" || falha "tentativas: $(grep -c put-item "$TMP/chamadas.log")"
[ "$(cut -f1 "$TMP/item")" = A ] && ok "A fica com a trava" || falha "dono final: $(cut -f1 "$TMP/item")"

echo "== ocupada até o fim da espera: desiste com erro"
limpa; ocupa B $(( agora + 600 ))
saida=$(roda A adquire) && falha "não desistiu" || ok "desiste"
grep -q 'não ficou livre em 60s (com B' <<<"$saida" && ok "erro com o dono" || falha "erro: $saida"
[ "$(grep -c put-item "$TMP/chamadas.log")" -eq 5 ] && ok "TRAVA_ESPERA/TRAVA_INTERVALO + 1 tentativas" || falha "tentativas: $(grep -c put-item "$TMP/chamadas.log")"
[ "$(cut -f1 "$TMP/item")" = B ] && ok "B continua com a trava" || falha "trava tomada"

echo "== vencida: adquire sem esperar"
limpa; ocupa B $(( agora - 1 ))
roda A adquire >/dev/null && ok "toma trava vencida" || falha "não tomou trava vencida"
[ "$(grep -c put-item "$TMP/chamadas.log")" -eq 1 ] && ok "na primeira tentativa" || falha "tentativas"

echo "== erro que não é de condição: falha na hora"
limpa
saida=$(roda A adquire FALSO_ERRO=AccessDeniedException) && falha "ignorou o erro" || ok "falha"
grep -q AccessDeniedException <<<"$saida" && ok "mostra o erro" || falha "erro: $saida"
[ "$(grep -c put-item "$TMP/chamadas.log")" -eq 1 ] && ok "sem esperar" || falha "tentou de novo"

echo "== libera"
limpa; ocupa A $(( agora + 600 ))
roda A libera >/dev/null && [ ! -f "$TMP/item" ] && ok "o dono libera" || falha "dono não liberou"
limpa; ocupa B $(( agora + 600 ))
if saida=$(roda A libera); then ok "outro dono: termina sem erro"; else falha "libera de outro: $saida"; fi
[ "$(cut -f1 "$TMP/item")" = B ] && ok "não apaga a trava de outro" || falha "apagou a trava de B"
grep -q 'nada a liberar (com B' <<<"$saida" && ok "avisa de quem é" || falha "aviso: $saida"
limpa
roda A libera >/dev/null && ok "livre: termina sem erro" || falha "libera sem trava"
limpa; ocupa A $(( agora + 600 ))
roda A libera FALSO_ERRO=AccessDeniedException >/dev/null && falha "ignorou erro ao liberar" || ok "erro ao liberar falha"

echo "== mostra e uso"
limpa
[ "$(roda A mostra)" = livre ] && ok "mostra livre" || falha "mostra: $(roda A mostra)"
ocupa B $(( agora + 600 ))
grep -q '^com B desde' <<<"$(roda A mostra)" && ok "mostra o dono" || falha "mostra: $(roda A mostra)"
saida=$(roda A outra) && falha "aceitou ação desconhecida" || ok "recusa ação desconhecida"
# O aws falso só aceita sgi-trava-teste: os casos acima já conferem o nome vindo de AMBIENTE.
saida=$(roda A mostra TRAVA_TABELA=outra) && falha "aceitou outra tabela" || ok "TRAVA_TABELA troca a tabela"

echo
[ "$falhas" -eq 0 ] && echo "todos os testes passaram" || { echo "$falhas falha(s)"; exit 1; }
