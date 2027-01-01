# secure_app_vault_persist_demo

Standalone EK-RA8D2 example exercising `fw_secure_app` persistent wrapped key-vault
storage across a simulated reboot (`RA8FW-2665`):
1. Verifies fail-closed behavior before a wrapped backend is registered.
2. Stores a 256-bit slot key and 128-bit KAK through an authenticated wrapped MRAM
   backend and verifies zero plaintext leakage in persisted bytes.
3. Unregisters/wipes RAM vault state (simulated reboot), re-registers backend,
   reloads from storage, and verifies identical `sha256XorChallenge` digest and KAK.
4. Injects a 1-bit storage tamper and verifies fail-closed rejection (`.invalid_state`).
