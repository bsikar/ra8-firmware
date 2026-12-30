#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# SHEBANG-SECURITY: -p blocks BASH_ENV and exported-function startup injection.
#
# Flash an Ethernet firmware image via SEGGER J-Link, configure the isolated
# bench NIC via ra8-hil-privileged net-prepare/net-cleanup, wait for ICMP reachability,
# and verify byte-exact TCP/UDP/HTTP traffic.

if [[ "$-" == *p* ]]; then
  unset -v BASH_ENV ENV
  declare -a ra8_startup_env_unset=()
  _ra8_startup_refuse() {
    printf 'error: privileged startup %s\n' "$1" >&2
    exit 1
  }
  ra8_startup_env_done_count=0
  while IFS= read -r -d '' ra8_startup_env_row; do
    ra8_startup_env_name="${ra8_startup_env_row%%=*}"
    case "$ra8_startup_env_name" in
      RA8_STARTUP_ENV_DONE)
        ra8_startup_env_done_count=$((ra8_startup_env_done_count + 1))
        ;;
      BASH_FUNC_*%% | BASH_FUNC_*'()') ra8_startup_env_unset+=(-u "$ra8_startup_env_name") ;;
    esac
  done < <(
    /usr/bin/env -u RA8_STARTUP_ENV_DONE -0 &&
      /usr/bin/printf 'RA8_STARTUP_ENV_DONE=1\0'
  )
  ((ra8_startup_env_done_count == 1)) && [[ "$ra8_startup_env_name" == RA8_STARTUP_ENV_DONE ]] || _ra8_startup_refuse 'environment enumeration was incomplete'
  if ((${#ra8_startup_env_unset[@]})); then
    [[ -z "${RA8_STARTUP_ENV_SCRUBBED-}" ]] || _ra8_startup_refuse 'scrub did not converge'
    ra8_startup_reentry="$0"
    [[ "$ra8_startup_reentry" == */* ]] || _ra8_startup_refuse 'requires a script path'
    if [[ "$ra8_startup_reentry" != /* ]]; then
      ra8_startup_reentry="$PWD/$ra8_startup_reentry"
    fi
    ra8_startup_check="$ra8_startup_reentry"
    while [[ "$ra8_startup_check" != "/" ]]; do
      [[ ! -L "$ra8_startup_check" ]] || _ra8_startup_refuse 'refuses a symlinked path'
      ra8_startup_parent="${ra8_startup_check%/*}"
      [[ -n "$ra8_startup_parent" ]] || ra8_startup_parent="/"
      [[ "$ra8_startup_parent" != "$ra8_startup_check" ]] ||
        _ra8_startup_refuse 'cannot validate its script path'
      ra8_startup_check="$ra8_startup_parent"
    done
    [[ -f "$ra8_startup_reentry" ]] || _ra8_startup_refuse 'refuses a non-regular path'
    if ! exec /usr/bin/env "${ra8_startup_env_unset[@]}" -u BASH_ENV -u ENV \
      -u RA8_STARTUP_ENV_DONE RA8_STARTUP_ENV_SCRUBBED=1 \
      /bin/bash -p -- "$ra8_startup_reentry" "$@"; then
      _ra8_startup_refuse 'could not enter sanitized process'
    fi
  fi
  unset -v ra8_startup_check ra8_startup_env_done_count
  unset -v ra8_startup_env_name ra8_startup_env_row
  unset -v ra8_startup_env_unset ra8_startup_parent ra8_startup_reentry
  unset -v RA8_STARTUP_ENV_DONE
  unset -v RA8_STARTUP_ENV_SCRUBBED
  unset -f _ra8_startup_refuse
fi

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=scripts/hil/lib/jlink_common.sh
source "${script_dir}/lib/jlink_common.sh"

usage() {
  cat <<'USAGE_EOF'
Usage: eth_tcp.sh --elf <path> --board-ip <ip> --port <port> --proto <tcp|udp|http> [options]
  --elf <path>             Firmware .elf image to flash and test
  --board-ip <ip>          Target IPv4 address on isolated bench link
  --port <port>            TCP/UDP port on board
  --proto <proto>          Probe protocol: tcp, udp, or http
  --payload-bytes <n>      Payload byte length for echo modes (default: 256)
  --boot-timeout <s>       Seconds to wait for ICMP ping readiness (default: 25)
  --probe-timeout <s>      Seconds for wire echo/HTTP probe (default: 15)
  --board <id>             Board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --serial <sn>            Override J-Link USB serial number
  --selftest               Run offline loopback TCP/UDP/HTTP selftests
  -h, --help               Show this help message
USAGE_EOF
}

require_arg() {
  if [ "$#" -lt 2 ] || [ -z "${2:-}" ]; then
    printf 'eth_tcp.sh: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

run_wire_probe() {
  local iface="$1" board_ip="$2" port="$3" proto="$4" payload_bytes="$5" probe_timeout_s="$6"
  PROTO="$proto" BOARD_IP="$board_ip" PORT="$port" \
    PAYLOAD_BYTES="$payload_bytes" PROBE_TIMEOUT_S="$probe_timeout_s" \
    USB_ETH_IFACE="$iface" python3 - <<'PY_EOF'
import os
import secrets
import socket
import sys

proto = os.environ["PROTO"]
ip = os.environ["BOARD_IP"]
port = int(os.environ["PORT"])
n = int(os.environ["PAYLOAD_BYTES"])
tmo = float(os.environ["PROBE_TIMEOUT_S"])
iface = os.environ.get("USB_ETH_IFACE", "")


def _bind_iface(sock: socket.socket) -> None:
    if iface:
        so_bindtodevice = getattr(socket, "SO_BINDTODEVICE", 25)
        sock.setsockopt(socket.SOL_SOCKET, so_bindtodevice, iface.encode())


if proto == "tcp":
    payload = secrets.token_bytes(n)
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        _bind_iface(sock)
        sock.settimeout(tmo)
        sock.connect((ip, port))
        sock.sendall(payload)
        got = bytearray()
        while len(got) < n:
            chunk = sock.recv(n - len(got))
            if not chunk:
                break
            got.extend(chunk)
    finally:
        sock.close()
    if bytes(got) != payload:
        print(f"eth_tcp.sh FAIL tcp: sent {n} bytes, got {len(got)}", file=sys.stderr)
        sys.exit(1)
    print(f"eth_tcp.sh PASS tcp: {n} bytes echoed byte-exact")
    sys.exit(0)

if proto == "udp":
    payload = secrets.token_bytes(min(n, 1024))
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        _bind_iface(sock)
        sock.settimeout(tmo)
        got = None
        for _ in range(3):
            sock.sendto(payload, (ip, port))
            try:
                data, _ = sock.recvfrom(2048)
                got = data
                break
            except TimeoutError:
                continue
        if got is None:
            print(f"eth_tcp.sh FAIL udp: no reply from {ip}:{port}", file=sys.stderr)
            sys.exit(1)
    finally:
        sock.close()
    if got != payload:
        print(f"eth_tcp.sh FAIL udp: sent {len(payload)}, got {len(got)}", file=sys.stderr)
        sys.exit(1)
    print(f"eth_tcp.sh PASS udp: {len(payload)} bytes echoed byte-exact")
    sys.exit(0)

if proto == "http":
    req = f"GET / HTTP/1.1\r\nHost: {ip}\r\nConnection: close\r\n\r\n".encode()
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        _bind_iface(sock)
        sock.settimeout(tmo)
        sock.connect((ip, port))
        sock.sendall(req)
        buf = bytearray()
        while len(buf) < 65536:
            chunk = sock.recv(4096)
            if not chunk:
                break
            buf.extend(chunk)
    finally:
        sock.close()
    if b"200 OK" not in buf:
        print(f"eth_tcp.sh FAIL http: missing 200 OK ({buf[:160]!r})", file=sys.stderr)
        sys.exit(1)
    print(f"eth_tcp.sh PASS http: 200 OK ({len(buf)} bytes)")
    sys.exit(0)

print(f"eth_tcp.sh FAIL: unsupported proto {proto!r}", file=sys.stderr)
sys.exit(1)
PY_EOF
}

run_eth_test() {
  local target_elf="$1" board_ip="$2" port="$3" proto="$4" payload_bytes="$5" boot_timeout_s="$6" probe_timeout_s="$7" board="$8" serial="$9"
  local jlink_device="" tmp_dir="" stripped_hex="" cmd_file="" jlink_log="" uart_log=""
  local uart_dev="${RA8_UART_DEV:-/dev/serial/by-id/usb-SEGGER_J-Link_${serial}-if00}"
  local uart_active=0
  local priv_helper="${RA8_HIL_PRIVILEGED:-/usr/local/libexec/ra8-hil-privileged}"
  local iface="${RA8_ETH_IFACE:-}"

  jlink_device="$(ra8_hil_jlink_device "$board")"
  _ra8_eth_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_eth_tcp.XXXXXX")"
  tmp_dir="$_ra8_eth_tmp"
  _ra8_eth_net_prepared=0
  _ra8_eth_priv="$priv_helper"
  _ra8_eth_uart_pid=""

  # shellcheck disable=SC2329  # invoked via EXIT/RETURN trap
  cleanup_eth_local() {
    if [ -n "${_ra8_eth_uart_pid:-}" ]; then
      kill "$_ra8_eth_uart_pid" 2>/dev/null || true
      wait "$_ra8_eth_uart_pid" 2>/dev/null || true
      _ra8_eth_uart_pid=""
    fi
    if [ "${_ra8_eth_net_prepared:-0}" -eq 1 ]; then
      sudo -n -- "$_ra8_eth_priv" net-cleanup >/dev/null 2>&1 || true
      _ra8_eth_net_prepared=0
    fi
    if [ -n "${_ra8_eth_tmp:-}" ]; then
      rm -rf "$_ra8_eth_tmp"
      _ra8_eth_tmp=""
    fi
  }
  trap cleanup_eth_local EXIT RETURN

  if [ "${RA8_ETH_SKIP_PRIVILEGED:-0}" != "1" ]; then
    if [ -z "$iface" ]; then
      iface="$(sudo -n -- "$priv_helper" --policy-interface)"
    fi
    sudo -n -- "$priv_helper" net-prepare "$board_ip" >/dev/null
    _ra8_eth_net_prepared=1
  fi

  uart_log="${tmp_dir}/uart.log"
  : >"$uart_log"
  if [ "${RA8_ETH_SKIP_UART:-0}" != "1" ] && [ -r "$uart_dev" ]; then
    stty -F "$uart_dev" 115200 raw -echo 2>/dev/null || true
    dd if="$uart_dev" iflag=nonblock of=/dev/null count=4 bs=1024 2>/dev/null || true
    if command -v stdbuf >/dev/null 2>&1; then
      stdbuf -o0 cat "$uart_dev" >"$uart_log" 2>/dev/null &
    else
      cat "$uart_dev" >"$uart_log" 2>/dev/null &
    fi
    _ra8_eth_uart_pid=$!
    uart_active=1
    sleep 0.2
  fi

  stripped_hex="${tmp_dir}/firmware_mram.hex"
  cmd_file="${tmp_dir}/eth.jlink"
  jlink_log="${tmp_dir}/jlink.log"
  ra8_hil_strip_elf_to_hex "$target_elf" "$stripped_hex"

  cat >"$cmd_file" <<JLINK_ETH_EOF
device ${jlink_device}
si SWD
speed 4000
RSetType 0
connect
halt
w2 0x4001E3FA 0xA502
w1 0x4001EA90 0x00
w2 0x4001E3FA 0xA500
loadfile ${stripped_hex}
r
g
q
JLINK_ETH_EOF

  ra8_hil_run_jlink "$serial" "$cmd_file" "$jlink_log" 60
  ra8_hil_check_flash_log "$jlink_log" "eth_tcp.sh"

  if [ "${RA8_ETH_SKIP_PRIVILEGED:-0}" != "1" ]; then
    sudo -n -- "$priv_helper" net-neigh-flush >/dev/null 2>&1 || true
  fi

  if [ "$uart_active" -eq 1 ]; then
    local ready=0 uart_deadline=$((SECONDS + boot_timeout_s))
    while [ "$SECONDS" -lt "$uart_deadline" ]; do
      if grep -qF "eth: ready" "$uart_log" 2>/dev/null; then
        ready=1
        break
      fi
      sleep 0.2
    done
    kill "$_ra8_eth_uart_pid" 2>/dev/null || true
    wait "$_ra8_eth_uart_pid" 2>/dev/null || true
    _ra8_eth_uart_pid=""
    printf -- '--- captured UART (%s) ---\n' "$uart_dev"
    sed 's/\r/\\r/g' "$uart_log" | head -n 30 | sed 's/^/[uart] /'
    printf -- '--- end ---\n'
    if [ "$ready" -ne 1 ]; then
      printf 'eth_tcp.sh: FAIL did not observe "eth: ready" within %ss\n' "$boot_timeout_s" >&2
      return 1
    fi
  fi

  if [ -n "$iface" ] && ip link show "$iface" >/dev/null 2>&1; then
    local carrier_deadline=$((SECONDS + 10)) carrier_ok=0
    while [ "$SECONDS" -lt "$carrier_deadline" ]; do
      if ip link show "$iface" | grep -qE 'state UP|LOWER_UP'; then
        carrier_ok=1
        break
      fi
      sleep 0.3
    done
    if [ "$carrier_ok" -ne 1 ]; then
      printf 'eth_tcp.sh: warn no carrier on %s after 10s\n' "$iface" >&2
    fi
  fi

  if [ "${RA8_ETH_SKIP_PING:-0}" != "1" ]; then
    local deadline=$((SECONDS + boot_timeout_s)) ping_ok=0
    if command -v arping >/dev/null 2>&1 && [ -n "$iface" ]; then
      while [ "$SECONDS" -lt "$deadline" ]; do
        if arping -c 1 -w 1 -I "$iface" "$board_ip" >/dev/null 2>&1; then
          ping_ok=1
          break
        fi
        sleep 0.5
      done
    else
      local -a ping_cmd=(ping -c 1 -W 1)
      if [ -n "$iface" ]; then
        ping_cmd+=(-I "$iface")
      fi
      while [ "$SECONDS" -lt "$deadline" ]; do
        if "${ping_cmd[@]}" "$board_ip" >/dev/null 2>&1; then
          ping_ok=1
          break
        fi
        sleep 0.5
      done
    fi
    if [ "$ping_ok" -ne 1 ]; then
      printf 'eth_tcp.sh: FAIL no ICMP/ARP reply from %s within %ss (iface=%s)\n' \
        "$board_ip" "$boot_timeout_s" "$iface" >&2
      if [ -n "$iface" ]; then
        ip -o addr show dev "$iface" 2>&1 | sed 's/^/    /' >&2 || true
      fi
      return 1
    fi
  fi

  run_wire_probe "$iface" "$board_ip" "$port" "$proto" "$payload_bytes" "$probe_timeout_s"
}

run_selftest() {
  local tmp_dir="" fake_elf="" fake_objcopy="" fake_jlink="" info_file="" srv_pid=""
  _ra8_eth_st_tmp="$(mktemp -d "${TMPDIR:-/tmp}/ra8_eth_selftest.XXXXXX")"
  tmp_dir="$_ra8_eth_st_tmp"
  _ra8_eth_st_pid=""
  # shellcheck disable=SC2329  # invoked via EXIT trap
  cleanup_eth_selftest() {
    if [ -n "${_ra8_eth_st_pid:-}" ]; then
      kill "$_ra8_eth_st_pid" 2>/dev/null || true
      wait "$_ra8_eth_st_pid" 2>/dev/null || true
    fi
    rm -rf "${_ra8_eth_st_tmp:-}"
  }
  trap cleanup_eth_selftest EXIT

  fake_elf="${tmp_dir}/rtos_tcpip_tcp_echo.elf"
  : >"$fake_elf"
  fake_objcopy="${tmp_dir}/fake_objcopy.sh"
  cat >"$fake_objcopy" <<'SH'
#!/bin/bash -p
printf ':00000001FF\n' >"${@: -1}"
SH
  chmod +x "$fake_objcopy"

  fake_jlink="${tmp_dir}/fake_jlink.sh"
  cat >"$fake_jlink" <<'SH'
#!/bin/bash -p
printf 'Programming flash [100%%] Done.\n'
SH
  chmod +x "$fake_jlink"

  info_file="${tmp_dir}/ports.txt"
  python3 - "$info_file" <<'PY_SRV' &
import socketserver
import sys
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

out_file = Path(sys.argv[1])


class TcpEcho(socketserver.BaseRequestHandler):
    def handle(self) -> None:
        while True:
            data = self.request.recv(4096)
            if not data:
                break
            if data.startswith(b"BAD"):
                self.request.sendall(b"NOPE")
            else:
                self.request.sendall(data)


class UdpEcho(socketserver.BaseRequestHandler):
    def handle(self) -> None:
        data, sock = self.request
        sock.sendto(data, self.client_address)


class HttpOk(BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        body = b"Hello from loopback"
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt: str, *args: object) -> None:
        pass


tcp_srv = socketserver.ThreadingTCPServer(("127.0.0.1", 0), TcpEcho)
udp_srv = socketserver.ThreadingUDPServer(("127.0.0.1", 0), UdpEcho)
http_srv = HTTPServer(("127.0.0.1", 0), HttpOk)

for s in (tcp_srv, udp_srv, http_srv):
    threading.Thread(target=s.serve_forever, daemon=True).start()

out_file.write_text(
    f"{tcp_srv.server_address[1]} {udp_srv.server_address[1]} {http_srv.server_address[1]}\n",
    encoding="utf-8",
)
threading.Event().wait(30)
PY_SRV
  srv_pid=$!
  _ra8_eth_st_pid="$srv_pid"

  local tries=0
  while [ ! -s "$info_file" ] && [ "$tries" -lt 100 ]; do
    sleep 0.05
    tries=$((tries + 1))
  done
  read -r tcp_port udp_port http_port <"$info_file"

  RA8_ETH_SKIP_PRIVILEGED=1 RA8_ETH_SKIP_UART=1 RA8_ETH_SKIP_PING=1 RA8_OBJCOPY="$fake_objcopy" RA8_JLINK_EXE="$fake_jlink" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --board-ip 127.0.0.1 --port "$tcp_port" --proto tcp --payload-bytes 256 >/dev/null

  RA8_ETH_SKIP_PRIVILEGED=1 RA8_ETH_SKIP_UART=1 RA8_ETH_SKIP_PING=1 RA8_OBJCOPY="$fake_objcopy" RA8_JLINK_EXE="$fake_jlink" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --board-ip 127.0.0.1 --port "$udp_port" --proto udp --payload-bytes 128 >/dev/null

  RA8_ETH_SKIP_PRIVILEGED=1 RA8_ETH_SKIP_UART=1 RA8_ETH_SKIP_PING=1 RA8_OBJCOPY="$fake_objcopy" RA8_JLINK_EXE="$fake_jlink" \
    "$0" --board ek-ra8d2 --serial 000000000001 --elf "$fake_elf" --board-ip 127.0.0.1 --port "$http_port" --proto http >/dev/null

  printf 'eth_tcp.sh --selftest: all checks passed\n'
}

elf_path=""
board_ip=""
port=""
proto=""
payload_bytes=256
boot_timeout_s=25
probe_timeout_s=15
board=""
serial=""
selftest=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --elf)
      require_arg "$1" "${2:-}"
      elf_path="$2"
      shift 2
      ;;
    --board-ip)
      require_arg "$1" "${2:-}"
      board_ip="$2"
      shift 2
      ;;
    --port)
      require_arg "$1" "${2:-}"
      port="$2"
      shift 2
      ;;
    --proto)
      require_arg "$1" "${2:-}"
      proto="$2"
      shift 2
      ;;
    --payload-bytes)
      require_arg "$1" "${2:-}"
      payload_bytes="$2"
      shift 2
      ;;
    --boot-timeout)
      require_arg "$1" "${2:-}"
      boot_timeout_s="$2"
      shift 2
      ;;
    --probe-timeout)
      require_arg "$1" "${2:-}"
      probe_timeout_s="$2"
      shift 2
      ;;
    --board)
      require_arg "$1" "${2:-}"
      board="$2"
      shift 2
      ;;
    --serial)
      require_arg "$1" "${2:-}"
      serial="$2"
      shift 2
      ;;
    --selftest)
      selftest=1
      shift
      ;;
    *)
      printf 'eth_tcp.sh: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ "$selftest" -eq 1 ]; then
  run_selftest
  exit 0
fi

if [ -z "$elf_path" ] || [ -z "$board_ip" ] || [ -z "$port" ] || [ -z "$proto" ]; then
  printf 'eth_tcp.sh: --elf, --board-ip, --port, and --proto are required\n' >&2
  usage >&2
  exit 2
fi

board="$(ra8_hil_resolve_board "$board" "$elf_path")"
serial="$(ra8_hil_default_serial "$board" "$serial")"

run_eth_test "$elf_path" "$board_ip" "$port" "$proto" "$payload_bytes" "$boot_timeout_s" "$probe_timeout_s" "$board" "$serial"
