//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `rsip_fields` register definitions and MMIO accessors.

pub const offsets = @import("rsip_offsets.zig");

pub const Ra8RsipCtrlBits = u8;
pub const k_ra8_rsip_ctrl_bit_enable: Ra8RsipCtrlBits = 0;
pub const k_ra8_rsip_ctrl_bit_bist: Ra8RsipCtrlBits = 1;
pub const k_ra8_rsip_ctrl_bit_reset: Ra8RsipCtrlBits = 2;
pub const k_ra8_rsip_ctrl_bit_dpa_arm: Ra8RsipCtrlBits = 3;
pub const k_ra8_rsip_ctrl_bit_irq_glob: Ra8RsipCtrlBits = 4;

pub const Ra8RsipStatusBits = u8;
pub const k_ra8_rsip_status_bit_ready: Ra8RsipStatusBits = 0;
pub const k_ra8_rsip_status_bit_busy: Ra8RsipStatusBits = 1;
pub const k_ra8_rsip_status_bit_bist_ok: Ra8RsipStatusBits = 2;
pub const k_ra8_rsip_status_bit_kv_ok: Ra8RsipStatusBits = 3;
pub const k_ra8_rsip_status_bit_huk_ok: Ra8RsipStatusBits = 4;
pub const k_ra8_rsip_status_bit_dpa_on: Ra8RsipStatusBits = 5;
pub const k_ra8_rsip_status_bit_err: Ra8RsipStatusBits = 7;

pub const Ra8RsipIsrBits = u8;
pub const k_ra8_rsip_isr_bit_done: Ra8RsipIsrBits = 0;
pub const k_ra8_rsip_isr_bit_rnd: Ra8RsipIsrBits = 1;
pub const k_ra8_rsip_isr_bit_hash: Ra8RsipIsrBits = 2;
pub const k_ra8_rsip_isr_bit_asym_done: Ra8RsipIsrBits = 3;
pub const k_ra8_rsip_isr_bit_kv_done: Ra8RsipIsrBits = 4;
pub const k_ra8_rsip_isr_bit_kdf_done: Ra8RsipIsrBits = 5;
pub const k_ra8_rsip_isr_bit_err: Ra8RsipIsrBits = 6;
pub const k_ra8_rsip_isr_bit_tamper: Ra8RsipIsrBits = 7;

pub const Ra8RsipMask = u32;
pub const k_ra8_rsip_mask_ctrl_enable: Ra8RsipMask = 0x00000001;
pub const k_ra8_rsip_mask_ctrl_bist: Ra8RsipMask = 0x00000002;
pub const k_ra8_rsip_mask_ctrl_reset: Ra8RsipMask = 0x00000004;
pub const k_ra8_rsip_mask_ctrl_dpa_arm: Ra8RsipMask = 0x00000008;
pub const k_ra8_rsip_mask_ctrl_irq_glob: Ra8RsipMask = 0x00000010;
pub const k_ra8_rsip_mask_status_ready: Ra8RsipMask = 0x00000001;
pub const k_ra8_rsip_mask_status_busy: Ra8RsipMask = 0x00000002;
pub const k_ra8_rsip_mask_status_bistok: Ra8RsipMask = 0x00000004;
pub const k_ra8_rsip_mask_status_kvok: Ra8RsipMask = 0x00000008;
pub const k_ra8_rsip_mask_status_hukok: Ra8RsipMask = 0x00000010;
pub const k_ra8_rsip_mask_status_dpa_on: Ra8RsipMask = 0x00000020;
pub const k_ra8_rsip_mask_status_err: Ra8RsipMask = 0x00000080;
pub const k_ra8_rsip_mask_isr_done: Ra8RsipMask = 0x00000001;
pub const k_ra8_rsip_mask_isr_rnd: Ra8RsipMask = 0x00000002;
pub const k_ra8_rsip_mask_isr_hash: Ra8RsipMask = 0x00000004;
pub const k_ra8_rsip_mask_isr_asym_done: Ra8RsipMask = 0x00000008;
pub const k_ra8_rsip_mask_isr_kv_done: Ra8RsipMask = 0x00000010;
pub const k_ra8_rsip_mask_isr_kdf_done: Ra8RsipMask = 0x00000020;
pub const k_ra8_rsip_mask_isr_err: Ra8RsipMask = 0x00000040;
pub const k_ra8_rsip_mask_isr_tamper: Ra8RsipMask = 0x00000080;
pub const k_ra8_rsip_mask_isr_all: Ra8RsipMask = 0x000000FF;
pub const k_ra8_rsip_mask_kv_busy: Ra8RsipMask = 0x80000000;
pub const k_ra8_rsip_mask_kv_ready: Ra8RsipMask = 0x80000000;

pub const Ra8RsipHashAlg = u32;
pub const k_ra8_rsip_hash_sha224: Ra8RsipHashAlg = 0x00000001;
pub const k_ra8_rsip_hash_sha256: Ra8RsipHashAlg = 0x00000002;
pub const k_ra8_rsip_hash_sha384: Ra8RsipHashAlg = 0x00000003;
pub const k_ra8_rsip_hash_sha512: Ra8RsipHashAlg = 0x00000004;
pub const k_ra8_rsip_hash_sha512_224: Ra8RsipHashAlg = 0x00000005;
pub const k_ra8_rsip_hash_sha512_256: Ra8RsipHashAlg = 0x00000006;
pub const k_ra8_rsip_hash_sha3_224: Ra8RsipHashAlg = 0x00000011;
pub const k_ra8_rsip_hash_sha3_256: Ra8RsipHashAlg = 0x00000012;
pub const k_ra8_rsip_hash_sha3_384: Ra8RsipHashAlg = 0x00000013;
pub const k_ra8_rsip_hash_sha3_512: Ra8RsipHashAlg = 0x00000014;
pub const k_ra8_rsip_hash_shake128: Ra8RsipHashAlg = 0x00000018;
pub const k_ra8_rsip_hash_shake256: Ra8RsipHashAlg = 0x00000019;

pub const Ra8RsipOemCmd = u32;
pub const k_ra8_rsip_oem_cmd_invalid: Ra8RsipOemCmd = 0;
pub const k_ra8_rsip_oem_cmd_aes128: Ra8RsipOemCmd = 5;
pub const k_ra8_rsip_oem_cmd_aes192: Ra8RsipOemCmd = 6;
pub const k_ra8_rsip_oem_cmd_aes256: Ra8RsipOemCmd = 7;
pub const k_ra8_rsip_oem_cmd_aes128_xts: Ra8RsipOemCmd = 8;
pub const k_ra8_rsip_oem_cmd_aes256_xts: Ra8RsipOemCmd = 9;
pub const k_ra8_rsip_oem_cmd_rsa2048_priv: Ra8RsipOemCmd = 13;
pub const k_ra8_rsip_oem_cmd_rsa3072_priv: Ra8RsipOemCmd = 15;
pub const k_ra8_rsip_oem_cmd_rsa4096_priv: Ra8RsipOemCmd = 17;
pub const k_ra8_rsip_oem_cmd_ecc_secp256r1_priv: Ra8RsipOemCmd = 23;
pub const k_ra8_rsip_oem_cmd_ecc_secp384r1_priv: Ra8RsipOemCmd = 25;
pub const k_ra8_rsip_oem_cmd_hmac_sha224: Ra8RsipOemCmd = 26;
pub const k_ra8_rsip_oem_cmd_hmac_sha256: Ra8RsipOemCmd = 27;
pub const k_ra8_rsip_oem_cmd_ecc_brain256r1_priv: Ra8RsipOemCmd = 29;
pub const k_ra8_rsip_oem_cmd_ecc_brain384r1_priv: Ra8RsipOemCmd = 31;
pub const k_ra8_rsip_oem_cmd_ecc_brain512r1_priv: Ra8RsipOemCmd = 33;
pub const k_ra8_rsip_oem_cmd_ecc_secp256k1_priv: Ra8RsipOemCmd = 35;
pub const k_ra8_rsip_oem_cmd_ecc_secp521r1_priv: Ra8RsipOemCmd = 37;
pub const k_ra8_rsip_oem_cmd_ecc_ed25519_priv: Ra8RsipOemCmd = 39;
pub const k_ra8_rsip_oem_cmd_hmac_sha384: Ra8RsipOemCmd = 40;
pub const k_ra8_rsip_oem_cmd_hmac_sha512: Ra8RsipOemCmd = 41;
pub const k_ra8_rsip_oem_cmd_hmac_sha512_224: Ra8RsipOemCmd = 42;
pub const k_ra8_rsip_oem_cmd_hmac_sha512_256: Ra8RsipOemCmd = 43;
pub const k_ra8_rsip_oem_cmd_chacha20: Ra8RsipOemCmd = 48;

pub const Ra8RsipKvOp = u32;
pub const k_ra8_rsip_kv_op_idle: Ra8RsipKvOp = 0x00000000;
pub const k_ra8_rsip_kv_op_read: Ra8RsipKvOp = 0x00000001;
pub const k_ra8_rsip_kv_op_write: Ra8RsipKvOp = 0x00000002;
pub const k_ra8_rsip_kv_op_erase: Ra8RsipKvOp = 0x00000003;
pub const k_ra8_rsip_kv_op_count: Ra8RsipKvOp = 0x00000004;

pub const Ra8RsipSymAlg = u8;
pub const k_ra8_rsip_sym_alg_aes128: Ra8RsipSymAlg = 1;
pub const k_ra8_rsip_sym_alg_aes192: Ra8RsipSymAlg = 2;
pub const k_ra8_rsip_sym_alg_aes256: Ra8RsipSymAlg = 3;
pub const k_ra8_rsip_sym_alg_chacha20: Ra8RsipSymAlg = 4;

pub const Ra8RsipHandleWord = u16;
pub const k_ra8_rsip_handle_words_aes128: Ra8RsipHandleWord = 8;
pub const k_ra8_rsip_handle_words_aes192: Ra8RsipHandleWord = 12;
pub const k_ra8_rsip_handle_words_aes256: Ra8RsipHandleWord = 12;
pub const k_ra8_rsip_handle_words_chacha20: Ra8RsipHandleWord = 12;
pub const k_ra8_rsip_handle_words_hmac_sha224: Ra8RsipHandleWord = 12;
pub const k_ra8_rsip_handle_words_hmac_sha256: Ra8RsipHandleWord = 12;
pub const k_ra8_rsip_handle_words_hmac_sha384: Ra8RsipHandleWord = 16;
pub const k_ra8_rsip_handle_words_hmac_sha512: Ra8RsipHandleWord = 20;
pub const k_ra8_rsip_handle_words_ecc256_priv: Ra8RsipHandleWord = 12;
pub const k_ra8_rsip_handle_words_ecc384_priv: Ra8RsipHandleWord = 16;
pub const k_ra8_rsip_handle_words_ecc521_priv: Ra8RsipHandleWord = 24;
pub const k_ra8_rsip_handle_words_rsa2048_priv: Ra8RsipHandleWord = 132;
pub const k_ra8_rsip_handle_words_rsa3072_priv: Ra8RsipHandleWord = 196;
pub const k_ra8_rsip_handle_words_rsa4096_priv: Ra8RsipHandleWord = 260;

pub const Ra8RsipKwOp = u32;
pub const k_ra8_rsip_kw_op_wrap: Ra8RsipKwOp = 0x00000001;
pub const k_ra8_rsip_kw_op_unwrap: Ra8RsipKwOp = 0x00000002;

pub const Ra8RsipDotfRoute = u32;
pub const k_ra8_rsip_dotf_off: Ra8RsipDotfRoute = 0x00000000;
pub const k_ra8_rsip_dotf_on: Ra8RsipDotfRoute = 0x00000001;

pub const Ra8RsipKdfOp = u32;
pub const k_ra8_rsip_kdf_op_huk_label: Ra8RsipKdfOp = 0x00000001;
pub const k_ra8_rsip_kdf_op_uid_label: Ra8RsipKdfOp = 0x00000002;
pub const k_ra8_rsip_kdf_op_hkdf_sha256: Ra8RsipKdfOp = 0x00000010;
pub const k_ra8_rsip_kdf_op_hkdf_sha384: Ra8RsipKdfOp = 0x00000011;
pub const k_ra8_rsip_kdf_op_hkdf_sha512: Ra8RsipKdfOp = 0x00000012;

pub const Ra8RsipLifeState = u32;
pub const k_ra8_rsip_life_cm: Ra8RsipLifeState = 0x00000000;
pub const k_ra8_rsip_life_ssd: Ra8RsipLifeState = 0x00000001;
pub const k_ra8_rsip_life_nsecsd: Ra8RsipLifeState = 0x00000002;
pub const k_ra8_rsip_life_dpl: Ra8RsipLifeState = 0x00000003;
pub const k_ra8_rsip_life_lcm: Ra8RsipLifeState = 0x00000004;
pub const k_ra8_rsip_life_rma: Ra8RsipLifeState = 0x00000005;

pub const Ra8RsipDebugLevel = u8;
pub const k_ra8_rsip_debug_al0: Ra8RsipDebugLevel = 0;
pub const k_ra8_rsip_debug_al1: Ra8RsipDebugLevel = 1;
pub const k_ra8_rsip_debug_al2: Ra8RsipDebugLevel = 2;

pub const Ra8RsipAesMode = u8;
pub const k_ra8_rsip_aes_mode_ecb: Ra8RsipAesMode = 0;
pub const k_ra8_rsip_aes_mode_cbc: Ra8RsipAesMode = 1;
pub const k_ra8_rsip_aes_mode_ctr: Ra8RsipAesMode = 2;
pub const k_ra8_rsip_aes_mode_gcm: Ra8RsipAesMode = 3;
pub const k_ra8_rsip_aes_mode_ccm: Ra8RsipAesMode = 4;
pub const k_ra8_rsip_aes_mode_xts: Ra8RsipAesMode = 5;
pub const k_ra8_rsip_aes_mode_cmac: Ra8RsipAesMode = 6;
pub const k_ra8_rsip_aes_mode_gmac: Ra8RsipAesMode = 7;

pub const Ra8RsipAesDir = u8;
pub const k_ra8_rsip_dir_encrypt: Ra8RsipAesDir = 0;
pub const k_ra8_rsip_dir_decrypt: Ra8RsipAesDir = 1;

pub const Ra8RsipCurve = u8;
pub const k_ra8_rsip_curve_secp192r1: Ra8RsipCurve = 0;
pub const k_ra8_rsip_curve_secp224r1: Ra8RsipCurve = 1;
pub const k_ra8_rsip_curve_secp256r1: Ra8RsipCurve = 2;
pub const k_ra8_rsip_curve_secp384r1: Ra8RsipCurve = 3;
pub const k_ra8_rsip_curve_secp521r1: Ra8RsipCurve = 4;
pub const k_ra8_rsip_curve_brain256r1: Ra8RsipCurve = 5;
pub const k_ra8_rsip_curve_brain384r1: Ra8RsipCurve = 6;
pub const k_ra8_rsip_curve_brain512r1: Ra8RsipCurve = 7;
pub const k_ra8_rsip_curve_ed25519: Ra8RsipCurve = 8;
pub const k_ra8_rsip_curve_secp256k1: Ra8RsipCurve = 9;

pub const Ra8RsipRsaSize = u16;
pub const k_ra8_rsip_rsa_1024: Ra8RsipRsaSize = 1024;
pub const k_ra8_rsip_rsa_2048: Ra8RsipRsaSize = 2048;
pub const k_ra8_rsip_rsa_3072: Ra8RsipRsaSize = 3072;
pub const k_ra8_rsip_rsa_4096: Ra8RsipRsaSize = 4096;

pub const Ra8RsipAsymOp = u32;
pub const k_ra8_rsip_asym_op_rsa_sign: Ra8RsipAsymOp = 0x00000001;
pub const k_ra8_rsip_asym_op_rsa_verify: Ra8RsipAsymOp = 0x00000002;
pub const k_ra8_rsip_asym_op_rsa_encrypt: Ra8RsipAsymOp = 0x00000003;
pub const k_ra8_rsip_asym_op_rsa_decrypt: Ra8RsipAsymOp = 0x00000004;
pub const k_ra8_rsip_asym_op_ecdsa_sign: Ra8RsipAsymOp = 0x00000005;
pub const k_ra8_rsip_asym_op_ecdsa_verify: Ra8RsipAsymOp = 0x00000006;
pub const k_ra8_rsip_asym_op_ecdh_compute: Ra8RsipAsymOp = 0x00000007;
pub const k_ra8_rsip_asym_op_ecc_keygen: Ra8RsipAsymOp = 0x00000008;
pub const k_ra8_rsip_asym_op_eddsa_sign: Ra8RsipAsymOp = 0x00000009;
pub const k_ra8_rsip_asym_op_eddsa_verify: Ra8RsipAsymOp = 0x0000000A;

pub const Ra8RsipRsaPad = u32;
pub const k_ra8_rsip_rsa_pad_pkcs1: Ra8RsipRsaPad = 0x00000001;
pub const k_ra8_rsip_rsa_pad_oaep: Ra8RsipRsaPad = 0x00000002;

pub const Ra8RsipTamperSrc = u32;
pub const k_ra8_rsip_tamper_src_ext0: Ra8RsipTamperSrc = 0x00000001;
pub const k_ra8_rsip_tamper_src_ext1: Ra8RsipTamperSrc = 0x00000002;
pub const k_ra8_rsip_tamper_src_ext2: Ra8RsipTamperSrc = 0x00000004;
pub const k_ra8_rsip_tamper_src_ext3: Ra8RsipTamperSrc = 0x00000008;
pub const k_ra8_rsip_tamper_src_ext4: Ra8RsipTamperSrc = 0x00000010;
pub const k_ra8_rsip_tamper_src_ext5: Ra8RsipTamperSrc = 0x00000020;
pub const k_ra8_rsip_tamper_src_volt: Ra8RsipTamperSrc = 0x00010000;
pub const k_ra8_rsip_tamper_src_clk: Ra8RsipTamperSrc = 0x00020000;
pub const k_ra8_rsip_tamper_src_self: Ra8RsipTamperSrc = 0x00040000;
pub const k_ra8_rsip_tamper_src_all: Ra8RsipTamperSrc = 0x0007003F;

pub const Ra8RsipChachaOp = u32;
pub const k_ra8_rsip_chacha_op_encrypt: Ra8RsipChachaOp = 0x00000001;
pub const k_ra8_rsip_chacha_op_decrypt: Ra8RsipChachaOp = 0x00000002;
pub const k_ra8_rsip_chacha_op_aead_encrypt: Ra8RsipChachaOp = 0x00000003;
pub const k_ra8_rsip_chacha_op_aead_decrypt: Ra8RsipChachaOp = 0x00000004;
pub const k_ra8_rsip_chacha_op_poly1305_mac: Ra8RsipChachaOp = 0x00000005;

pub const Ra8RsipSizes = u16;
pub const k_ra8_rsip_sha224_digest_bytes: Ra8RsipSizes = 28;
pub const k_ra8_rsip_sha256_digest_bytes: Ra8RsipSizes = 32;
pub const k_ra8_rsip_sha256_digest_words: Ra8RsipSizes = 8;
pub const k_ra8_rsip_sha384_digest_bytes: Ra8RsipSizes = 48;
pub const k_ra8_rsip_sha512_digest_bytes: Ra8RsipSizes = 64;
pub const k_ra8_rsip_sha512_224_digest_bytes: Ra8RsipSizes = 28;
pub const k_ra8_rsip_sha512_256_digest_bytes: Ra8RsipSizes = 32;
pub const k_ra8_rsip_sha3_224_digest_bytes: Ra8RsipSizes = 28;
pub const k_ra8_rsip_sha3_256_digest_bytes: Ra8RsipSizes = 32;
pub const k_ra8_rsip_sha3_384_digest_bytes: Ra8RsipSizes = 48;
pub const k_ra8_rsip_sha3_512_digest_bytes: Ra8RsipSizes = 64;
pub const k_ra8_rsip_aes_block_bytes: Ra8RsipSizes = 16;
pub const k_ra8_rsip_aes128_key_bytes: Ra8RsipSizes = 16;
pub const k_ra8_rsip_aes192_key_bytes: Ra8RsipSizes = 24;
pub const k_ra8_rsip_aes256_key_bytes: Ra8RsipSizes = 32;
pub const k_ra8_rsip_chacha_key_bytes: Ra8RsipSizes = 32;
pub const k_ra8_rsip_chacha_nonce_bytes: Ra8RsipSizes = 12;
pub const k_ra8_rsip_poly1305_tag_bytes: Ra8RsipSizes = 16;
pub const k_ra8_rsip_gcm_tag_bytes: Ra8RsipSizes = 16;
pub const k_ra8_rsip_ccm_tag_bytes: Ra8RsipSizes = 16;
pub const k_ra8_rsip_huk_bytes: Ra8RsipSizes = 32;
pub const k_ra8_rsip_uid_bytes: Ra8RsipSizes = 16;
pub const k_ra8_rsip_trng_word_bytes: Ra8RsipSizes = 4;
pub const k_ra8_rsip_kv_slot_bytes: Ra8RsipSizes = 64;
pub const k_ra8_rsip_kv_slot_count: Ra8RsipSizes = 16;

pub inline fn ra8_rsip_reg32(offset: offsets.Ra8RsipOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (offsets.k_ra8_rsip_base_addr + offset)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_rsip_aes_dir_t = Ra8RsipAesDir;
pub const ra8_rsip_aes_mode_t = Ra8RsipAesMode;
pub const ra8_rsip_curve_t = Ra8RsipCurve;
pub const ra8_rsip_debug_level_t = Ra8RsipDebugLevel;
pub const ra8_rsip_hash_alg_t = Ra8RsipHashAlg;
pub const ra8_rsip_kdf_op_t = Ra8RsipKdfOp;
pub const ra8_rsip_life_state_t = Ra8RsipLifeState;
pub const ra8_rsip_oem_cmd_t = Ra8RsipOemCmd;
pub const ra8_rsip_rsa_pad_t = Ra8RsipRsaPad;
pub const ra8_rsip_rsa_size_t = Ra8RsipRsaSize;
