# rsip_sha256_kat

On-silicon qualification and FIPS 180-4 known-answer test for `ra8_rsip_sha256`.
`ra8_rot` re-computes an image digest through this function, so its correctness is
security-critical; the app hashes three published NIST vectors on the real M85
-- the empty string, `"abc"`, and a two-block message -- and validates the digests.

## Backend Observability and Qualification Status

Cryptographic backend selection is made observable in test output:
no software fallback may be reported as a hardware KAT pass.

1. **Observable Backend Query:**
   The test queries `ra8_rsip_get_backend(k_ra8_rsip_op_sha256)`. When running the
   in-tree software implementation, it emits:
   ```
   rsip sha256: backend=software KAT OK
   ```
   It will never emit a bare hardware KAT pass when executing software fallbacks.

2. **TRNG Fail-Closed Verification:**
   The RSIP-E50D TRNG has no documented public register interface; `ra8_rsip_trng_read`
   fails closed with `k_ra8_err_not_supported`. The test verifies that this error code
   is returned and that the output buffer remains unmutated, rather than accepting
   canned or predictable entropy.

3. **Hardware Qualification Status:**
   Hardware qualification remains incomplete pending an approved RSIP-E50D driver
   path. The RA8D2 Hardware User's Manual (Ch 52, pp. 3302-3307) publishes no
   public MMIO register map for RSIP-E50D (`0x403B0000` is undocumented, and
   direct probes to invented offsets fail on silicon). Upstream `renesas/fsp`
   distributes obfuscated C procedure sources under `ra/fsp/src/r_rsip_protected/`
   with `BSD-3-Clause` SPDX notices (no NDA and no closed `librsip.a`), but
   vendoring them requires an explicit ADR-0026 SOUP exception; see
   `docs/VENDOR_BLOBS.md`.

The root-of-trust image digest in `ra8_rot` works reliably on silicon because it
deliberately uses the verified, constant-time software backend.
