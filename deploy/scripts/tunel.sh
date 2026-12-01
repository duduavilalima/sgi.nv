#!/usr/bin/env bash
# Sobe ou derruba o túnel WireGuard do peer runner (10.8.0.200) no runner do GitHub.
# Passos provados no spike S10 (docs/SPIKES_DEPLOY_ONLINE.md do sgi). Precisa de sudo e de
# wireguard-tools. Cópia do deploy/scripts/tunel.sh do sgi (T-031; T-035): mudar nos dois.
#
# O handshake é com a sgi (10.8.0.1), o servidor do túnel. A sgi-nv (10.0.2.10) é alcançada
# através dela, pela NAT do túnel.
#
# Uso:
#   WG_RUNNER_CONF="$(cat runner-sgi.conf)" deploy/scripts/tunel.sh sobe
#   deploy/scripts/tunel.sh derruba     # no workflow, num passo com if: always()
# Variáveis:
#   WG_RUNNER_CONF  .conf do peer, com a chave privada (secret do repositório); só para "sobe"
#   ALVO            IP que o ping usa para provocar e conferir o handshake (padrão 10.8.0.1)
set -euo pipefail

IF=wg0
CONF=/etc/wireguard/$IF.conf
ALVO=${ALVO:-10.8.0.1}

sobe() {
  [ -n "${WG_RUNNER_CONF:-}" ] || { echo "erro: WG_RUNNER_CONF vazio (secret do repositório)" >&2; exit 1; }
  sudo install -d -m 700 /etc/wireguard
  printf '%s\n' "$WG_RUNNER_CONF" | sudo tee "$CONF" >/dev/null
  sudo chmod 600 "$CONF"
  sudo wg-quick up "$IF"
  # O handshake só acontece com tráfego: o ping o provoca, por até ~30 s.
  for _ in $(seq 1 15); do
    ping -c1 -W2 "$ALVO" >/dev/null && break
    sleep 1
  done
  sudo wg show "$IF" latest-handshakes | awk '$2 == 0 { exit 1 }' \
    || { echo "erro: sem handshake com $ALVO" >&2; exit 1; }
  echo "túnel de pé ($IF, handshake com $ALVO)"
}

derruba() {
  # /etc/wireguard é 700 (root): decide pela interface, não pelo arquivo.
  if ip link show "$IF" >/dev/null 2>&1; then
    sudo wg-quick down "$IF" || sudo ip link delete "$IF"
  fi
  sudo rm -f "$CONF"
  if ip link show "$IF" >/dev/null 2>&1; then
    echo "erro: $IF continua de pé" >&2; exit 1
  fi
  echo "túnel derrubado; $IF não existe mais"
}

case "${1:-}" in
  sobe) sobe ;;
  derruba) derruba ;;
  *) echo "uso: $0 sobe|derruba" >&2; exit 64 ;;
esac
