#!/usr/bin/env bash
# Teste do liga-instancias.sh sem AWS: um aws falso guarda o estado de cada instância em arquivos
# e registra as chamadas. Confere a ordem (cada instância running e com status OK antes da
# próxima), que uma ligada não é religada, a espera de uma em stopping e as recusas (tag sem
# instância, tag repetida). Cópia do teste do sgi (T-031, T-033; T-035): mudar nos dois.
#
#   deploy/scripts/tests/liga-instancias.sh
set -euo pipefail

SCRIPT=$(cd "$(dirname "$0")/.." && pwd)/liga-instancias.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

falhas=0
ok() { echo "ok   $*"; }
falha() { echo "FALHA $*"; falhas=$((falhas + 1)); }

# aws falso. Estado em $TMP/estado/<id>; tag -> id em $TMP/tags/<tag> (um id por linha).
cat >"$TMP/aws" <<'FIM'
#!/usr/bin/env bash
D=$(dirname "$0")
echo "$*" >>"$D/chamadas.log"
id_de() { while [ $# -gt 0 ]; do [ "$1" = --instance-ids ] && { echo "$2"; return; }; shift; done; }
case "$2" in
  describe-instances)
    tag=$(sed -n 's/.*Name=tag:Name,Values=\([^ ]*\).*/\1/p' <<<"$*")
    [ -f "$D/tags/$tag" ] || exit 0
    while read -r id; do printf '%s\t%s\n' "$id" "$(cat "$D/estado/$id")"; done <"$D/tags/$tag" ;;
  start-instances) echo pending >"$D/estado/$(id_de "$@")" ;;
  wait)
    id=$(id_de "$@")
    case "$3" in
      instance-stopped) echo stopped >"$D/estado/$id" ;;
      instance-running) [ "$(cat "$D/estado/$id")" = stopped ] && exit 255; echo running >"$D/estado/$id" ;;
      instance-status-ok) [ "$(cat "$D/estado/$id")" = running ] || exit 255 ;;
    esac ;;
esac
FIM
chmod +x "$TMP/aws"

prepara() { # <nome>=<id>:<estado> ...
  rm -rf "$TMP/estado" "$TMP/tags" "$TMP/chamadas.log"
  mkdir -p "$TMP/estado" "$TMP/tags"
  for par in "$@"; do
    nome=${par%%=*} resto=${par#*=}
    echo "${resto#*:}" >"$TMP/estado/${resto%%:*}"
    echo "${resto%%:*}" >>"$TMP/tags/sgi-ec2-$nome-teste"
  done
}
roda() { AMBIENTE=teste AWS=$TMP/aws "$SCRIPT" "$@" 2>&1; }
chamadas() { sed -n "s/^ec2 \(start-instances\|wait [a-z-]*\) .*--instance-ids \([^ ]*\).*/\1 \2/p" "$TMP/chamadas.log" | tr '\n' ';'; }

echo "== tudo desligado: liga na ordem db → sgi → sgi-nv"
prepara db=i-db:stopped sgi=i-sgi:stopped sgi-nv=i-nv:stopped
if saida=$(roda db sgi sgi-nv); then ok "liga as três"; else falha "ligar: $saida"; fi
esperado="start-instances i-db;wait instance-running i-db;wait instance-status-ok i-db;"
esperado+="start-instances i-sgi;wait instance-running i-sgi;wait instance-status-ok i-sgi;"
esperado+="start-instances i-nv;wait instance-running i-nv;wait instance-status-ok i-nv;"
[ "$(chamadas)" = "$esperado" ] && ok "cada uma running e com status OK antes da próxima" || falha "ordem: $(chamadas)"
grep -q 'Name=instance-state-name,Values=pending,running,stopping,stopped' "$TMP/chamadas.log" \
  && ok "ignora instâncias terminadas" || falha "filtro de estado"

echo "== tudo já ligado: nenhum start, sem erro"
prepara db=i-db:running sgi=i-sgi:running sgi-nv=i-nv:running
if roda db sgi sgi-nv >/dev/null; then ok "termina sem erro"; else falha "erro com tudo ligado"; fi
grep -q start-instances "$TMP/chamadas.log" && falha "deu start em instância ligada" || ok "nenhum start"

echo "== já ligada não recebe start; stopping é esperada antes do start"
prepara db=i-db:running sgi=i-sgi:stopping
roda db sgi >/dev/null || falha "ligar com db running e sgi stopping"
esperado="wait instance-running i-db;wait instance-status-ok i-db;"
esperado+="wait instance-stopped i-sgi;start-instances i-sgi;wait instance-running i-sgi;wait instance-status-ok i-sgi;"
[ "$(chamadas)" = "$esperado" ] && ok "db sem start; sgi esperada até parar e ligada" || falha "chamadas: $(chamadas)"

echo "== recusas"
prepara db=i-db:stopped
saida=$(roda db sgi) && falha "aceitou tag sem instância" || { grep -q 'nenhuma instância com a tag Name=sgi-ec2-sgi-teste' <<<"$saida" && ok "recusa tag sem instância"; }
prepara db=i-db1:stopped db=i-db2:stopped
saida=$(roda db) && falha "aceitou tag repetida" || { grep -q 'mais de uma instância' <<<"$saida" && ok "recusa tag repetida"; }
grep -q start-instances "$TMP/chamadas.log" && falha "deu start com tag repetida" || ok "nenhum start com tag repetida"
saida=$(roda) && falha "aceitou sem argumentos" || ok "recusa sem argumentos"

echo
[ "$falhas" -eq 0 ] && echo "todos os testes passaram" || { echo "$falhas falha(s)"; exit 1; }
