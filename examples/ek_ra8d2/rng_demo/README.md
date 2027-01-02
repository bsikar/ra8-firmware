# rng_demo

Probes hardware RSIP-E51A TRNG via `hal.rsip.trngRead()` and `fw_crypto_random()`
(linked directly via `.libs`, zero `off_target_libs`). When `RA8FW-1896`
delivers hardware RSIP TRNG, this demo automatically switches to hardware
entropy validation. While hardware TRNG is unimplemented, it explicitly
verifies that both `hal.rsip.trngRead()` and `fw_crypto_random()` fail closed
with zeroed output buffers, then runs a labeled deterministic software
SHA-256 counter self-test with non-stuck and non-repeating block checks.
