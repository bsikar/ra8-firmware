//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `rsip_fields` register definitions and MMIO accessors.

pub const offsets = @import("rsip_offsets.zig");

pub const ra8_rsip_ctrl_bits_t = u8;
pub const k_ra8_rsip_ctrl_bit_enable: ra8_rsip_ctrl_bits_t = 0;
pub const k_ra8_rsip_ctrl_bit_bist: ra8_rsip_ctrl_bits_t = 1;
pub const k_ra8_rsip_ctrl_bit_reset: ra8_rsip_ctrl_bits_t = 2;
pub const k_ra8_rsip_ctrl_bit_dpa_arm: ra8_rsip_ctrl_bits_t = 3;
pub const k_ra8_rsip_ctrl_bit_irq_glob: ra8_rsip_ctrl_bits_t = 4;

pub const ra8_rsip_status_bits_t = u8;
pub const k_ra8_rsip_status_bit_ready: ra8_rsip_status_bits_t = 0;
pub const k_ra8_rsip_status_bit_busy: ra8_rsip_status_bits_t = 1;
pub const k_ra8_rsip_status_bit_bist_ok: ra8_rsip_status_bits_t = 2;
pub const k_ra8_rsip_status_bit_kv_ok: ra8_rsip_status_bits_t = 3;
pub const k_ra8_rsip_status_bit_huk_ok: ra8_rsip_status_bits_t = 4;
pub const k_ra8_rsip_status_bit_dpa_on: ra8_rsip_status_bits_t = 5;
pub const k_ra8_rsip_status_bit_err: ra8_rsip_status_bits_t = 7;

pub const ra8_rsip_isr_bits_t = u8;
pub const k_ra8_rsip_isr_bit_done: ra8_rsip_isr_bits_t = 0;
pub const k_ra8_rsip_isr_bit_rnd: ra8_rsip_isr_bits_t = 1;
pub const k_ra8_rsip_isr_bit_hash: ra8_rsip_isr_bits_t = 2;
pub const k_ra8_rsip_isr_bit_asym_done: ra8_rsip_isr_bits_t = 3;
pub const k_ra8_rsip_isr_bit_kv_done: ra8_rsip_isr_bits_t = 4;
pub const k_ra8_rsip_isr_bit_kdf_done: ra8_rsip_isr_bits_t = 5;
pub const k_ra8_rsip_isr_bit_err: ra8_rsip_isr_bits_t = 6;
pub const k_ra8_rsip_isr_bit_tamper: ra8_rsip_isr_bits_t = 7;

pub const ra8_rsip_mask_t = u32;
pub const k_ra8_rsip_mask_ctrl_enable: ra8_rsip_mask_t = 0x00000001;
pub const k_ra8_rsip_mask_ctrl_bist: ra8_rsip_mask_t = 0x00000002;
pub const k_ra8_rsip_mask_ctrl_reset: ra8_rsip_mask_t = 0x00000004;
pub const k_ra8_rsip_mask_ctrl_dpa_arm: ra8_rsip_mask_t = 0x00000008;
pub const k_ra8_rsip_mask_ctrl_irq_glob: ra8_rsip_mask_t = 0x00000010;
pub const k_ra8_rsip_mask_status_ready: ra8_rsip_mask_t = 0x00000001;
pub const k_ra8_rsip_mask_status_busy: ra8_rsip_mask_t = 0x00000002;
pub const k_ra8_rsip_mask_status_bistok: ra8_rsip_mask_t = 0x00000004;
pub const k_ra8_rsip_mask_status_kvok: ra8_rsip_mask_t = 0x00000008;
pub const k_ra8_rsip_mask_status_hukok: ra8_rsip_mask_t = 0x00000010;
pub const k_ra8_rsip_mask_status_dpa_on: ra8_rsip_mask_t = 0x00000020;
pub const k_ra8_rsip_mask_status_err: ra8_rsip_mask_t = 0x00000080;
pub const k_ra8_rsip_mask_isr_done: ra8_rsip_mask_t = 0x00000001;
pub const k_ra8_rsip_mask_isr_rnd: ra8_rsip_mask_t = 0x00000002;
pub const k_ra8_rsip_mask_isr_hash: ra8_rsip_mask_t = 0x00000004;
pub const k_ra8_rsip_mask_isr_asym_done: ra8_rsip_mask_t = 0x00000008;
pub const k_ra8_rsip_mask_isr_kv_done: ra8_rsip_mask_t = 0x00000010;
pub const k_ra8_rsip_mask_isr_kdf_done: ra8_rsip_mask_t = 0x00000020;
pub const k_ra8_rsip_mask_isr_err: ra8_rsip_mask_t = 0x00000040;
pub const k_ra8_rsip_mask_isr_tamper: ra8_rsip_mask_t = 0x00000080;
pub const k_ra8_rsip_mask_isr_all: ra8_rsip_mask_t = 0x000000FF;
pub const k_ra8_rsip_mask_kv_busy: ra8_rsip_mask_t = 0x80000000;
pub const k_ra8_rsip_mask_kv_ready: ra8_rsip_mask_t = 0x80000000;

pub const ra8_rsip_hash_alg_t = u32;
pub const k_ra8_rsip_hash_sha224: ra8_rsip_hash_alg_t = 0x00000001;
pub const k_ra8_rsip_hash_sha256: ra8_rsip_hash_alg_t = 0x00000002;
pub const k_ra8_rsip_hash_sha384: ra8_rsip_hash_alg_t = 0x00000003;
pub const k_ra8_rsip_hash_sha512: ra8_rsip_hash_alg_t = 0x00000004;
pub const k_ra8_rsip_hash_sha512_224: ra8_rsip_hash_alg_t = 0x00000005;
pub const k_ra8_rsip_hash_sha512_256: ra8_rsip_hash_alg_t = 0x00000006;
pub const k_ra8_rsip_hash_sha3_224: ra8_rsip_hash_alg_t = 0x00000011;
pub const k_ra8_rsip_hash_sha3_256: ra8_rsip_hash_alg_t = 0x00000012;
pub const k_ra8_rsip_hash_sha3_384: ra8_rsip_hash_alg_t = 0x00000013;
pub const k_ra8_rsip_hash_sha3_512: ra8_rsip_hash_alg_t = 0x00000014;
pub const k_ra8_rsip_hash_shake128: ra8_rsip_hash_alg_t = 0x00000018;
pub const k_ra8_rsip_hash_shake256: ra8_rsip_hash_alg_t = 0x00000019;

pub const ra8_rsip_oem_cmd_t = u32;
pub const k_ra8_rsip_oem_cmd_invalid: ra8_rsip_oem_cmd_t = 0;
pub const k_ra8_rsip_oem_cmd_aes128: ra8_rsip_oem_cmd_t = 5;
pub const k_ra8_rsip_oem_cmd_aes192: ra8_rsip_oem_cmd_t = 6;
pub const k_ra8_rsip_oem_cmd_aes256: ra8_rsip_oem_cmd_t = 7;
pub const k_ra8_rsip_oem_cmd_aes128_xts: ra8_rsip_oem_cmd_t = 8;
pub const k_ra8_rsip_oem_cmd_aes256_xts: ra8_rsip_oem_cmd_t = 9;
pub const k_ra8_rsip_oem_cmd_rsa2048_priv: ra8_rsip_oem_cmd_t = 13;
pub const k_ra8_rsip_oem_cmd_rsa3072_priv: ra8_rsip_oem_cmd_t = 15;
pub const k_ra8_rsip_oem_cmd_rsa4096_priv: ra8_rsip_oem_cmd_t = 17;
pub const k_ra8_rsip_oem_cmd_ecc_secp256r1_priv: ra8_rsip_oem_cmd_t = 23;
pub const k_ra8_rsip_oem_cmd_ecc_secp384r1_priv: ra8_rsip_oem_cmd_t = 25;
pub const k_ra8_rsip_oem_cmd_hmac_sha224: ra8_rsip_oem_cmd_t = 26;
pub const k_ra8_rsip_oem_cmd_hmac_sha256: ra8_rsip_oem_cmd_t = 27;
pub const k_ra8_rsip_oem_cmd_ecc_brain256r1_priv: ra8_rsip_oem_cmd_t = 29;
pub const k_ra8_rsip_oem_cmd_ecc_brain384r1_priv: ra8_rsip_oem_cmd_t = 31;
pub const k_ra8_rsip_oem_cmd_ecc_brain512r1_priv: ra8_rsip_oem_cmd_t = 33;
pub const k_ra8_rsip_oem_cmd_ecc_secp256k1_priv: ra8_rsip_oem_cmd_t = 35;
pub const k_ra8_rsip_oem_cmd_ecc_secp521r1_priv: ra8_rsip_oem_cmd_t = 37;
pub const k_ra8_rsip_oem_cmd_ecc_ed25519_priv: ra8_rsip_oem_cmd_t = 39;
pub const k_ra8_rsip_oem_cmd_hmac_sha384: ra8_rsip_oem_cmd_t = 40;
pub const k_ra8_rsip_oem_cmd_hmac_sha512: ra8_rsip_oem_cmd_t = 41;
pub const k_ra8_rsip_oem_cmd_hmac_sha512_224: ra8_rsip_oem_cmd_t = 42;
pub const k_ra8_rsip_oem_cmd_hmac_sha512_256: ra8_rsip_oem_cmd_t = 43;
pub const k_ra8_rsip_oem_cmd_chacha20: ra8_rsip_oem_cmd_t = 48;

pub const ra8_rsip_kv_op_t = u32;
pub const k_ra8_rsip_kv_op_idle: ra8_rsip_kv_op_t = 0x00000000;
pub const k_ra8_rsip_kv_op_read: ra8_rsip_kv_op_t = 0x00000001;
pub const k_ra8_rsip_kv_op_write: ra8_rsip_kv_op_t = 0x00000002;
pub const k_ra8_rsip_kv_op_erase: ra8_rsip_kv_op_t = 0x00000003;
pub const k_ra8_rsip_kv_op_count: ra8_rsip_kv_op_t = 0x00000004;

pub const ra8_rsip_sym_alg_t = u8;
pub const k_ra8_rsip_sym_alg_aes128: ra8_rsip_sym_alg_t = 1;
pub const k_ra8_rsip_sym_alg_aes192: ra8_rsip_sym_alg_t = 2;
pub const k_ra8_rsip_sym_alg_aes256: ra8_rsip_sym_alg_t = 3;
pub const k_ra8_rsip_sym_alg_chacha20: ra8_rsip_sym_alg_t = 4;

pub const ra8_rsip_handle_word_t = u16;
pub const k_ra8_rsip_handle_words_aes128: ra8_rsip_handle_word_t = 8;
pub const k_ra8_rsip_handle_words_aes192: ra8_rsip_handle_word_t = 12;
pub const k_ra8_rsip_handle_words_aes256: ra8_rsip_handle_word_t = 12;
pub const k_ra8_rsip_handle_words_chacha20: ra8_rsip_handle_word_t = 12;
pub const k_ra8_rsip_handle_words_hmac_sha224: ra8_rsip_handle_word_t = 12;
pub const k_ra8_rsip_handle_words_hmac_sha256: ra8_rsip_handle_word_t = 12;
pub const k_ra8_rsip_handle_words_hmac_sha384: ra8_rsip_handle_word_t = 16;
pub const k_ra8_rsip_handle_words_hmac_sha512: ra8_rsip_handle_word_t = 20;
pub const k_ra8_rsip_handle_words_ecc256_priv: ra8_rsip_handle_word_t = 12;
pub const k_ra8_rsip_handle_words_ecc384_priv: ra8_rsip_handle_word_t = 16;
pub const k_ra8_rsip_handle_words_ecc521_priv: ra8_rsip_handle_word_t = 24;
pub const k_ra8_rsip_handle_words_rsa2048_priv: ra8_rsip_handle_word_t = 132;
pub const k_ra8_rsip_handle_words_rsa3072_priv: ra8_rsip_handle_word_t = 196;
pub const k_ra8_rsip_handle_words_rsa4096_priv: ra8_rsip_handle_word_t = 260;

pub const ra8_rsip_kw_op_t = u32;
pub const k_ra8_rsip_kw_op_wrap: ra8_rsip_kw_op_t = 0x00000001;
pub const k_ra8_rsip_kw_op_unwrap: ra8_rsip_kw_op_t = 0x00000002;

pub const ra8_rsip_dotf_route_t = u32;
pub const k_ra8_rsip_dotf_off: ra8_rsip_dotf_route_t = 0x00000000;
pub const k_ra8_rsip_dotf_on: ra8_rsip_dotf_route_t = 0x00000001;

pub const ra8_rsip_kdf_op_t = u32;
pub const k_ra8_rsip_kdf_op_huk_label: ra8_rsip_kdf_op_t = 0x00000001;
pub const k_ra8_rsip_kdf_op_uid_label: ra8_rsip_kdf_op_t = 0x00000002;
pub const k_ra8_rsip_kdf_op_hkdf_sha256: ra8_rsip_kdf_op_t = 0x00000010;
pub const k_ra8_rsip_kdf_op_hkdf_sha384: ra8_rsip_kdf_op_t = 0x00000011;
pub const k_ra8_rsip_kdf_op_hkdf_sha512: ra8_rsip_kdf_op_t = 0x00000012;

pub const ra8_rsip_life_state_t = u32;
pub const k_ra8_rsip_life_cm: ra8_rsip_life_state_t = 0x00000000;
pub const k_ra8_rsip_life_ssd: ra8_rsip_life_state_t = 0x00000001;
pub const k_ra8_rsip_life_nsecsd: ra8_rsip_life_state_t = 0x00000002;
pub const k_ra8_rsip_life_dpl: ra8_rsip_life_state_t = 0x00000003;
pub const k_ra8_rsip_life_lcm: ra8_rsip_life_state_t = 0x00000004;
pub const k_ra8_rsip_life_rma: ra8_rsip_life_state_t = 0x00000005;

pub const ra8_rsip_debug_level_t = u8;
pub const k_ra8_rsip_debug_al0: ra8_rsip_debug_level_t = 0;
pub const k_ra8_rsip_debug_al1: ra8_rsip_debug_level_t = 1;
pub const k_ra8_rsip_debug_al2: ra8_rsip_debug_level_t = 2;

pub const ra8_rsip_aes_mode_t = u8;
pub const k_ra8_rsip_aes_mode_ecb: ra8_rsip_aes_mode_t = 0;
pub const k_ra8_rsip_aes_mode_cbc: ra8_rsip_aes_mode_t = 1;
pub const k_ra8_rsip_aes_mode_ctr: ra8_rsip_aes_mode_t = 2;
pub const k_ra8_rsip_aes_mode_gcm: ra8_rsip_aes_mode_t = 3;
pub const k_ra8_rsip_aes_mode_ccm: ra8_rsip_aes_mode_t = 4;
pub const k_ra8_rsip_aes_mode_xts: ra8_rsip_aes_mode_t = 5;
pub const k_ra8_rsip_aes_mode_cmac: ra8_rsip_aes_mode_t = 6;
pub const k_ra8_rsip_aes_mode_gmac: ra8_rsip_aes_mode_t = 7;

pub const ra8_rsip_aes_dir_t = u8;
pub const k_ra8_rsip_dir_encrypt: ra8_rsip_aes_dir_t = 0;
pub const k_ra8_rsip_dir_decrypt: ra8_rsip_aes_dir_t = 1;

pub const ra8_rsip_curve_t = u8;
pub const k_ra8_rsip_curve_secp192r1: ra8_rsip_curve_t = 0;
pub const k_ra8_rsip_curve_secp224r1: ra8_rsip_curve_t = 1;
pub const k_ra8_rsip_curve_secp256r1: ra8_rsip_curve_t = 2;
pub const k_ra8_rsip_curve_secp384r1: ra8_rsip_curve_t = 3;
pub const k_ra8_rsip_curve_secp521r1: ra8_rsip_curve_t = 4;
pub const k_ra8_rsip_curve_brain256r1: ra8_rsip_curve_t = 5;
pub const k_ra8_rsip_curve_brain384r1: ra8_rsip_curve_t = 6;
pub const k_ra8_rsip_curve_brain512r1: ra8_rsip_curve_t = 7;
pub const k_ra8_rsip_curve_ed25519: ra8_rsip_curve_t = 8;
pub const k_ra8_rsip_curve_secp256k1: ra8_rsip_curve_t = 9;

pub const ra8_rsip_rsa_size_t = u16;
pub const k_ra8_rsip_rsa_1024: ra8_rsip_rsa_size_t = 1024;
pub const k_ra8_rsip_rsa_2048: ra8_rsip_rsa_size_t = 2048;
pub const k_ra8_rsip_rsa_3072: ra8_rsip_rsa_size_t = 3072;
pub const k_ra8_rsip_rsa_4096: ra8_rsip_rsa_size_t = 4096;

pub const ra8_rsip_asym_op_t = u32;
pub const k_ra8_rsip_asym_op_rsa_sign: ra8_rsip_asym_op_t = 0x00000001;
pub const k_ra8_rsip_asym_op_rsa_verify: ra8_rsip_asym_op_t = 0x00000002;
pub const k_ra8_rsip_asym_op_rsa_encrypt: ra8_rsip_asym_op_t = 0x00000003;
pub const k_ra8_rsip_asym_op_rsa_decrypt: ra8_rsip_asym_op_t = 0x00000004;
pub const k_ra8_rsip_asym_op_ecdsa_sign: ra8_rsip_asym_op_t = 0x00000005;
pub const k_ra8_rsip_asym_op_ecdsa_verify: ra8_rsip_asym_op_t = 0x00000006;
pub const k_ra8_rsip_asym_op_ecdh_compute: ra8_rsip_asym_op_t = 0x00000007;
pub const k_ra8_rsip_asym_op_ecc_keygen: ra8_rsip_asym_op_t = 0x00000008;
pub const k_ra8_rsip_asym_op_eddsa_sign: ra8_rsip_asym_op_t = 0x00000009;
pub const k_ra8_rsip_asym_op_eddsa_verify: ra8_rsip_asym_op_t = 0x0000000A;

pub const ra8_rsip_rsa_pad_t = u32;
pub const k_ra8_rsip_rsa_pad_pkcs1: ra8_rsip_rsa_pad_t = 0x00000001;
pub const k_ra8_rsip_rsa_pad_oaep: ra8_rsip_rsa_pad_t = 0x00000002;

pub const ra8_rsip_tamper_src_t = u32;
pub const k_ra8_rsip_tamper_src_ext0: ra8_rsip_tamper_src_t = 0x00000001;
pub const k_ra8_rsip_tamper_src_ext1: ra8_rsip_tamper_src_t = 0x00000002;
pub const k_ra8_rsip_tamper_src_ext2: ra8_rsip_tamper_src_t = 0x00000004;
pub const k_ra8_rsip_tamper_src_ext3: ra8_rsip_tamper_src_t = 0x00000008;
pub const k_ra8_rsip_tamper_src_ext4: ra8_rsip_tamper_src_t = 0x00000010;
pub const k_ra8_rsip_tamper_src_ext5: ra8_rsip_tamper_src_t = 0x00000020;
pub const k_ra8_rsip_tamper_src_volt: ra8_rsip_tamper_src_t = 0x00010000;
pub const k_ra8_rsip_tamper_src_clk: ra8_rsip_tamper_src_t = 0x00020000;
pub const k_ra8_rsip_tamper_src_self: ra8_rsip_tamper_src_t = 0x00040000;
pub const k_ra8_rsip_tamper_src_all: ra8_rsip_tamper_src_t = 0x0007003F;

pub const ra8_rsip_chacha_op_t = u32;
pub const k_ra8_rsip_chacha_op_encrypt: ra8_rsip_chacha_op_t = 0x00000001;
pub const k_ra8_rsip_chacha_op_decrypt: ra8_rsip_chacha_op_t = 0x00000002;
pub const k_ra8_rsip_chacha_op_aead_encrypt: ra8_rsip_chacha_op_t = 0x00000003;
pub const k_ra8_rsip_chacha_op_aead_decrypt: ra8_rsip_chacha_op_t = 0x00000004;
pub const k_ra8_rsip_chacha_op_poly1305_mac: ra8_rsip_chacha_op_t = 0x00000005;

pub const ra8_rsip_sizes_t = u16;
pub const k_ra8_rsip_sha224_digest_bytes: ra8_rsip_sizes_t = 28;
pub const k_ra8_rsip_sha256_digest_bytes: ra8_rsip_sizes_t = 32;
pub const k_ra8_rsip_sha256_digest_words: ra8_rsip_sizes_t = 8;
pub const k_ra8_rsip_sha384_digest_bytes: ra8_rsip_sizes_t = 48;
pub const k_ra8_rsip_sha512_digest_bytes: ra8_rsip_sizes_t = 64;
pub const k_ra8_rsip_sha512_224_digest_bytes: ra8_rsip_sizes_t = 28;
pub const k_ra8_rsip_sha512_256_digest_bytes: ra8_rsip_sizes_t = 32;
pub const k_ra8_rsip_sha3_224_digest_bytes: ra8_rsip_sizes_t = 28;
pub const k_ra8_rsip_sha3_256_digest_bytes: ra8_rsip_sizes_t = 32;
pub const k_ra8_rsip_sha3_384_digest_bytes: ra8_rsip_sizes_t = 48;
pub const k_ra8_rsip_sha3_512_digest_bytes: ra8_rsip_sizes_t = 64;
pub const k_ra8_rsip_aes_block_bytes: ra8_rsip_sizes_t = 16;
pub const k_ra8_rsip_aes128_key_bytes: ra8_rsip_sizes_t = 16;
pub const k_ra8_rsip_aes192_key_bytes: ra8_rsip_sizes_t = 24;
pub const k_ra8_rsip_aes256_key_bytes: ra8_rsip_sizes_t = 32;
pub const k_ra8_rsip_chacha_key_bytes: ra8_rsip_sizes_t = 32;
pub const k_ra8_rsip_chacha_nonce_bytes: ra8_rsip_sizes_t = 12;
pub const k_ra8_rsip_poly1305_tag_bytes: ra8_rsip_sizes_t = 16;
pub const k_ra8_rsip_gcm_tag_bytes: ra8_rsip_sizes_t = 16;
pub const k_ra8_rsip_ccm_tag_bytes: ra8_rsip_sizes_t = 16;
pub const k_ra8_rsip_huk_bytes: ra8_rsip_sizes_t = 32;
pub const k_ra8_rsip_uid_bytes: ra8_rsip_sizes_t = 16;
pub const k_ra8_rsip_trng_word_bytes: ra8_rsip_sizes_t = 4;
pub const k_ra8_rsip_kv_slot_bytes: ra8_rsip_sizes_t = 64;
pub const k_ra8_rsip_kv_slot_count: ra8_rsip_sizes_t = 16;

pub inline fn ra8_rsip_reg32(offset: offsets.ra8_rsip_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (offsets.k_ra8_rsip_base_addr + offset)));
}
