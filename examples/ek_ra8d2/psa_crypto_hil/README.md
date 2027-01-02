# psa_crypto_hil

On-silicon known-answer test for the freestanding Zig software crypto backend
(`fw_tls` / `fw_crypto`) on the M85 -- the hardware counterpart of the host
`tests/misc/tests/psa_real_kat.zig`.

`ra8_rot` needs SHA-256 and ECDSA-P256 verify to authenticate images, and the
RSIP crypto hardware is non-functional on this silicon (see `libs/hal/ra8_hal/src/rsip.zig`), so
the software backend is not a fallback here -- it is the thing the root of trust
actually runs. This app proves it works on the real part against published
vectors:

| primitive | vector |
|---|---|
| SHA-256("abc") | FIPS 180-4 |
| AES-128-GCM encrypt + decrypt | GCM spec (McGrew/Viega) Test Case 3 |
| ECDSA-P256/SHA-256 verify | RFC 6979 A.2.5 ("sample"), plus a tamper case |

The app build links the freestanding Zig `fw_tls_crypto` archive
(`libs/security/fw_tls`) as a software-only crypto backend with no
hardware-accelerator dispatch.

**The RNG shim is test-only.** the deterministic test RNG shim supplies a deterministic RNG
and a stub millisecond clock callback purely so `psa_crypto_init` succeeds; the KAT
operations draw no randomness, so this is sound here and nowhere else. A
production build needs a real entropy source.
