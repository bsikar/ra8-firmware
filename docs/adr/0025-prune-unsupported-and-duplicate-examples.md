# ADR-0025: Prune `_unsupported` and Duplicate Examples Before Zig Porting

## Status

Accepted -- 2026-12-14 (`RA8FW-1518`).

## Context

Six unvalidated legacy C applications sat under `examples/_unsupported/`:

- `audio_loopback`
- `motor_3phase`
- `threadx_https_client`
- `threadx_nimble_peripheral`
- `threadx_sdcard_demo`
- `usb_audio_device`

None of these apps are executed by EIL or HIL CI, yet they remained wired into
`tests/zig_build_graph/app_shape_ledger.tsv`, `app_table_tail.zig`, CMake/Zig
cross-build discovery, and `config/first_party_language_allowlist.txt`, and they
kept dead references to legacy C SOUP (`mbedtls`, `netxduo`, `nimble`,
`threadx`). Similarly, Theme T3 identified duplicate example pairs (such as
`usb_cdc_echo` vs `threadx_usbx_cdc_demo`, resolved for bare-metal in
`RA8FW-1274`).

## Decision

1. **Delete `examples/_unsupported/*`:** Remove all six `_unsupported` apps and
   the `_unsupported` tier rather than porting unrunnable legacy demos to Zig.
2. **Retire `mbedtls_psa_rng.c` test fixture:** Delete
   `examples/_unsupported/threadx_https_client/src/mbedtls_psa_rng.c` and its
   dedicated wrapper test `test_mbedtls_psa_rng`
   (`tests/security/tests/mbedtls_psa_rng_test.zig`); active firmware apps
   carry their own Zig `mbedtls_psa_external_get_random` hooks while Mbed TLS
   is being retired.
3. **Do not carry Theme T3 duplicates into Zig:** `usb_cdc_echo` already runs
   on bare-metal `ra8_usb_cdc` (`RA8FW-1274`), and `threadx_usbx_cdc_demo` is
   retired with ThreadX/USBX (`RA8FW-1621`).
4. **Update ledgers and tooling:** Remove `_unsupported` entries from
   `tests/zig_build_graph/app_shape_ledger.tsv`, `app_table_tail.zig`,
   `scripts/emu/matrix.sh`, `just/filter.just`, `tools/ra8_dev`, and
   `config/first_party_language_allowlist.txt`.

## Consequences

- Eliminates six dead C apps and seven C source entries from the language
  ledger before the `RA8FW-1602` Zig-only port wave.
- Unblocks clean retirement of `mbedtls`, `netxduo`, `nimble`, and `threadx`
  SOUP consumers (`RA8FW-1621`, `RA8FW-1639`).

## References

- `RA8FW-1518`, `RA8FW-1274`, `RA8FW-1432`, `RA8FW-1621`, `RA8FW-1639`
