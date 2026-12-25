# tls_client

TLS client over `fw_tls` plus `ra8_net_pal` (`ra8_tcpip` transport), closing the
example-coverage gap -- neither library had a standalone example.

The board brings up the console, the on-board RMII PHY pins with ETHA0/RMAC0 and
the RSIP engine, boots `fw_rtos` with a single worker driving `ra8_tcpip`, opens a TCP
socket to a test TLS endpoint, then opens an `fw_tls` session whose BIO
callbacks are bound to the `ra8_tcpip` socket and drives the handshake to completion.
Randomness comes from the PSA crypto layer, seeded from the RSIP TRNG through the
`mbedtls_psa_external_get_random()` hook. It then sends one application record,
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

## Blocked on

Two things nothing off-target can supply, so this app cannot be gated by an
emulator run the way `rtos_tcpip_tcp_echo` is:

- **A crypto-complete TLS server on the wire.** The in-process peer is a
  plaintext Ethernet/ARP/IPv4/ICMP/TCP stack with no TLS. It can echo TCP bytes,
  but it cannot complete a TLS handshake.
- **An entropy source under emulation.** The handshake seeds PSA from the RSIP
  TRNG, which is not modelled -- the RSIP register file is vendor-invented and is
  routed to software crypto on silicon.

Closing that needs a TLS-server role in the emulated network peer plus a modelled
or deterministic entropy source under the open board-emulator fidelity epic;
the example-gap work delivered this application rather than those emulator
models. Meanwhile the transport and
facade glue are proven by `tests/wireless/src/test_ra8_tls_net.c`, which drives the same API
over the `ra8_net_pal` loopback frame ring with MC/DC vectors for every compound
decision, and on the bench the app runs end to end against a real
`openssl s_server`.
