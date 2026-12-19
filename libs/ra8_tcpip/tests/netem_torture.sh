#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# RA8FW-1729: Optional Linux network-namespace + `tc netem` impaired-link
# helper script for kernel-level validation alongside the pure-Zig virtual
# link torture suite (`tests/tcp_torture_test.zig`).
#
# Usage (requires CAP_NET_ADMIN / root on Linux):
#   sudo ./libs/ra8_tcpip/tests/netem_torture.sh [loss|reorder|dup|mtu-blackhole|combined]

set -euo pipefail

PROFILE="${1:-combined}"
NS_A="ra8-tcpip-a"
NS_B="ra8-tcpip-b"
VETH_A="veth-ra8-a"
VETH_B="veth-ra8-b"

cleanup() {
    ip netns del "${NS_A}" 2>/dev/null || true
    ip netns del "${NS_B}" 2>/dev/null || true
}
trap cleanup EXIT

if [[ "${EUID}" -ne 0 ]]; then
    echo "netem_torture.sh: requires root (CAP_NET_ADMIN) for ip netns / tc netem" >&2
    exit 1
fi

cleanup
ip netns add "${NS_A}"
ip netns add "${NS_B}"
ip link add "${VETH_A}" type veth peer name "${VETH_B}"
ip link set "${VETH_A}" netns "${NS_A}"
ip link set "${VETH_B}" netns "${NS_B}"

ip -n "${NS_A}" addr add 10.77.0.1/24 dev "${VETH_A}"
ip -n "${NS_B}" addr add 10.77.0.2/24 dev "${VETH_B}"
ip -n "${NS_A}" addr add fd00:ra8::1/64 dev "${VETH_A}" 2>/dev/null || true
ip -n "${NS_B}" addr add fd00:ra8::2/64 dev "${VETH_B}" 2>/dev/null || true
ip -n "${NS_A}" link set lo up
ip -n "${NS_B}" link set lo up
ip -n "${NS_A}" link set "${VETH_A}" up
ip -n "${NS_B}" link set "${VETH_B}" up

case "${PROFILE}" in
    loss)
        NETEM_ARGS="loss 10% 25%"
        ;;
    reorder)
        NETEM_ARGS="delay 20ms 10ms reorder 25% 50%"
        ;;
    dup)
        NETEM_ARGS="duplicate 15%"
        ;;
    mtu-blackhole)
        ip -n "${NS_B}" link set dev "${VETH_B}" mtu 700
        NETEM_ARGS="delay 10ms"
        ;;
    combined)
        NETEM_ARGS="delay 15ms 5ms loss 5% duplicate 2% reorder 10% 50%"
        ;;
    *)
        echo "Unknown profile: ${PROFILE} (expected: loss|reorder|dup|mtu-blackhole|combined)" >&2
        exit 2
        ;;
esac

# shellcheck disable=SC2086
ip netns exec "${NS_A}" tc qdisc add dev "${VETH_A}" root netem ${NETEM_ARGS}
# shellcheck disable=SC2086
ip netns exec "${NS_B}" tc qdisc add dev "${VETH_B}" root netem ${NETEM_ARGS}

echo "[netem_torture] profile=${PROFILE} active between ${NS_A} (10.77.0.1) and ${NS_B} (10.77.0.2)"
ip netns exec "${NS_A}" ping -c 5 -W 2 10.77.0.2
echo "[netem_torture] probe passed"
