# tls_client

TLS client over `fw_tls` plus `ra8_net_pal` (`ra8_tcpip` transport), closing the
example-coverage gap -- neither library had a standalone example.

The board brings up the console, the on-board RMII PHY pins with ETHA0/RMAC0 and
the RSIP engine, boots `fw_rtos` with a single worker driving `ra8_tcpip`, opens a TCP
socket to a test TLS endpoint, then opens an `fw_tls` session whose BIO
callbacks are bound to the `ra8_tcpip` socket and drives the handshake to completion.
Randomness comes from the PSA crypto layer, seeded from the RSIP TRNG through the
`fw_tls_external_get_random()` hook. It then sends one application record,
reads one back, and prints the negotiated cipher suite and the peer-verification
result -- **reported, not fatal**, so a self-signed server certificate is fine.

That covers the whole surface added: session open, handshake, send,
recv, plus cipher-suite, verify-result and MSS-clamp queries.

## MSS clamp under the MTU=128 limitation

The RA8D2 ESWM has a documented large-frame egress defect, so the whole
networking stack is pinned to a 128-byte MTU. `fw_tls_mss_clamp()` subtracts the
fixed IPv4 and TCP header overhead to yield an MSS that keeps every TCP segment
-- TLS record bytes included -- inside one in-spec frame. `ra8_tcpip` IP fragmentation is
also enabled, so any oversized datagram is split into frames the MAC transmits
cleanly.

The app's build requires the `fw_rtos`, `ra8_tcpip`, and `fw_tls` build-table options, and the
build graph **skips this app** unless all three are enabled -- which is
what keeps the bare-metal default configuration building cleanly.

## Bench & emulator prerequisites

- **RSIP initialization (`run_bist = false`) & fail-closed entropy:** Per
  `docs/HARDWARE_BRINGUP.md`, `hal.rsip.init(.{ .run_bist = true })` cannot
  succeed on RA8D2 silicon without Renesas's sealed RSIP procedure driver, so
  `tls_client` initializes RSIP with `.run_bist = false`. On default
  freestanding builds (`insecure_stub_crypto=false`), `hal.rsip.init` fails
  closed with `not_supported` (`0x107`), and `tls_client` logs a UART diagnostic
  (`[tls] FATAL: RSIP hardware entropy unavailable (not_supported); halting`)
  before halting in `wfi`.
- **Bench TLS server:** Connect EK-RA8D2 RMII Ethernet directly to a host
  configured with `192.168.1.1/24` (board uses static `192.168.1.42/24`,
  gateway `192.168.1.1`) and run a TLS 1.3 endpoint on port `4433`, e.g.
  `openssl s_server -accept 4433 -cert cert.pem -key key.pem -tls1_3`.
- **Emulator limitations:** Two things nothing off-target currently supplies, so
  this app cannot be gated by default EIL runs the way `rtos_tcpip_tcp_echo` is:
  - **A crypto-complete TLS server on the wire.** The in-process peer is a
    plaintext Ethernet/ARP/IPv4/ICMP/TCP stack with no TLS.
  - **A modelled RSIP TRNG entropy source.** Default freestanding builds fail
    closed rather than supplying weak stub entropy.

Closing that needs a TLS-server role in the emulated network peer plus a modelled
or deterministic entropy source under the open board-emulator fidelity epic;
the example-gap work delivered this application rather than those emulator
models. Meanwhile the transport and
facade glue are proven by `tests/wireless/src/test_ra8_tls_net.c`, which drives the same API
over the `ra8_net_pal` loopback frame ring with MC/DC vectors for every compound
decision, and on the bench the app runs end to end against a real
`openssl s_server`.
