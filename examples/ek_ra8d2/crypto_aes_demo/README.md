# crypto_aes_demo

Verifies AES-128-GCM via `fw_crypto` on EK-RA8D2 (linked directly via `.libs`,
zero `off_target_libs`):
1. Runs a NIST SP 800-38D AES-128-GCM Known Answer Test (Test Case 2) checking
   exact ciphertext and 16-byte authentication tag bytes.
2. Round-trips an application payload with AAD through encrypt/decrypt.
3. Confirms tampered ciphertext/tag authentication rejection.
4. Queries `hal.rsip.getBackend()` and reports the active backend name so
   software KAT and future hardware RSIP-E51A (`RA8FW-1897`) runs are
   unambiguously distinguished.
