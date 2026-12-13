const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_hw_error: ra8_err_t = 0x0204;
const k_ra8_err_null_ptr: ra8_err_t = 0x0504;
const k_ra8_err_validation_failed: ra8_err_t = 0x0501;

const P256_SUCCESS: c_int = 0;
const P256_INVALID_PUBKEY: c_int = -2;
const P256_INVALID_PRIVKEY: c_int = -3;

const k_blc_aes128_bits: c_uint = 128;
const k_blc_sec1_tag_idx: usize = 0;
const k_blc_sec1_xy_offset: usize = 1;
const k_blc_sec1_uncompressed_tag: u8 = 0x04;
const k_ra8_dfu_enc_nonce_iv_bytes: usize = 16;

pub const ra8_dfu_enc_key_record_t = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    flags: u32 = 0,
    key_id: u32 = 0,
    priv_scalar: [32]u8 = @splat(0),
    pub_fingerprint: [12]u8 = @splat(0),
    crc32: u32 = 0,
};

pub const ra8_dfu_enc_key_slot_t = extern struct {
    backend: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
    key_id: u32 = 0,
    flags: u32 = 0,
    priv_scalar: [32]u8 = @splat(0),
    pub_fingerprint: [12]u8 = @splat(0),
};

const ra8_dfu_enc_key_read_rsip_fn_t = *const fn (u32, *ra8_dfu_enc_key_slot_t) callconv(.c) ra8_err_t;
const ra8_dfu_enc_key_read_otp_fn_t = *const fn (*ra8_dfu_enc_key_record_t) callconv(.c) ra8_err_t;
const ra8_dfu_enc_key_read_dev_fn_t = *const fn (*ra8_dfu_enc_key_record_t) callconv(.c) ra8_err_t;

pub const ra8_dfu_enc_key_provider_t = extern struct {
    read_rsip: ?ra8_dfu_enc_key_read_rsip_fn_t = null,
    read_otp: ?ra8_dfu_enc_key_read_otp_fn_t = null,
    read_dev: ?ra8_dfu_enc_key_read_dev_fn_t = null,
    allow_dev: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
};

const ra8_dfu_decrypt_ecdh_fn_t = *const fn (?[*]const u8, ?[*]const u8, ?[*]u8) callconv(.c) ra8_err_t;
const ra8_dfu_decrypt_aes_ctr_fn_t = *const fn (?[*]const u8, ?[*]const u8, ?[*]const u8, ?[*]u8, u32) callconv(.c) ra8_err_t;
const ra8_dfu_decrypt_sha256_fn_t = *const fn (?[*]const u8, u32, ?[*]u8) callconv(.c) ra8_err_t;

const ra8_dfu_decrypt_crypto_t = extern struct {
    ecdh_p256: ra8_dfu_decrypt_ecdh_fn_t,
    aes128_ctr: ra8_dfu_decrypt_aes_ctr_fn_t,
    sha256: ra8_dfu_decrypt_sha256_fn_t,
};

const mbedtls_aes_context = extern struct {
    opaque_bytes: [256]u8 align(4) = @splat(0),
};

extern fn p256_ecdh_shared_secret(shared_secret: [*]u8, private_key: [*]const u8, peer_public_key: [*]const u8) callconv(.c) c_int;
extern fn mbedtls_aes_init(ctx: *mbedtls_aes_context) callconv(.c) void;
extern fn mbedtls_aes_free(ctx: *mbedtls_aes_context) callconv(.c) void;
extern fn mbedtls_aes_setkey_enc(ctx: *mbedtls_aes_context, key: [*]const u8, keybits: c_uint) callconv(.c) c_int;
extern fn mbedtls_aes_crypt_ctr(
    ctx: *mbedtls_aes_context,
    length: usize,
    nc_off: *usize,
    nonce_counter: *[16]u8,
    stream_block: *[16]u8,
    input: [*]const u8,
    output: [*]u8,
) callconv(.c) c_int;
extern fn mbedtls_platform_zeroize(buf: *anyopaque, len: usize) callconv(.c) void;
extern fn ra8_rsip_sha256(data: [*]const u8, len: u32, out32: [*]u8) callconv(.c) ra8_err_t;
extern fn ra8_dfu_enc_key_default_provider() callconv(.c) *const ra8_dfu_enc_key_provider_t;
extern fn ra8_dfu_decrypt_set_crypto(crypto: *const ra8_dfu_decrypt_crypto_t) callconv(.c) ra8_err_t;
extern fn ra8_dfu_decrypt_set_key_provider(provider: *const ra8_dfu_enc_key_provider_t) callconv(.c) ra8_err_t;
const OptInDevKeyFn = *const fn (*ra8_dfu_enc_key_record_t) callconv(.c) bool;

fn blc_opt_in_dev_key_get(out_record: *ra8_dfu_enc_key_record_t) bool {
    const getter = @extern(?OptInDevKeyFn, .{
        .name = "blc_opt_in_dev_key_get",
        .linkage = .weak,
    }) orelse return false;
    return getter(out_record);
}

fn blc_p256m_ecdh(
    priv_scalar32: ?[*]const u8,
    peer_pubkey65: ?[*]const u8,
    out_shared32: ?[*]u8,
) callconv(.c) ra8_err_t {
    const priv = priv_scalar32 orelse return k_ra8_err_null_ptr;
    const peer = peer_pubkey65 orelse return k_ra8_err_null_ptr;
    const out = out_shared32 orelse return k_ra8_err_null_ptr;
    if (peer[k_blc_sec1_tag_idx] != k_blc_sec1_uncompressed_tag) {
        return k_ra8_err_validation_failed;
    }
    const rc = p256_ecdh_shared_secret(out, priv, peer + k_blc_sec1_xy_offset);
    if (rc == P256_SUCCESS) return k_ra8_ok;
    if (rc == P256_INVALID_PUBKEY or rc == P256_INVALID_PRIVKEY) return k_ra8_err_validation_failed;
    return k_ra8_err_hw_error;
}

fn blc_tfpsa_aes128_ctr(
    key16: ?[*]const u8,
    iv16: ?[*]const u8,
    in: ?[*]const u8,
    out: ?[*]u8,
    len: u32,
) callconv(.c) ra8_err_t {
    const k = key16 orelse return k_ra8_err_null_ptr;
    const iv = iv16 orelse return k_ra8_err_null_ptr;
    const src = in orelse return k_ra8_err_null_ptr;
    const dst = out orelse return k_ra8_err_null_ptr;
    if (len == 0) return k_ra8_ok;

    var ctx = mbedtls_aes_context{};
    mbedtls_aes_init(&ctx);

    var nonce_ctr: [k_ra8_dfu_enc_nonce_iv_bytes]u8 = @splat(0);
    var stream_block: [k_ra8_dfu_enc_nonce_iv_bytes]u8 = @splat(0);
    @memcpy(&nonce_ctr, iv[0..k_ra8_dfu_enc_nonce_iv_bytes]);

    var nc_off: usize = 0;
    var rc = mbedtls_aes_setkey_enc(&ctx, k, k_blc_aes128_bits);
    if (rc == 0) {
        rc = mbedtls_aes_crypt_ctr(&ctx, len, &nc_off, &nonce_ctr, &stream_block, src, dst);
    }

    mbedtls_platform_zeroize(&stream_block, stream_block.len);
    mbedtls_platform_zeroize(&nonce_ctr, nonce_ctr.len);
    mbedtls_aes_free(&ctx);

    return if (rc == 0) k_ra8_ok else k_ra8_err_hw_error;
}

fn blc_rsip_sha256_oneshot(data: ?[*]const u8, len: u32, out32: ?[*]u8) callconv(.c) ra8_err_t {
    const out = out32 orelse return k_ra8_err_null_ptr;
    const s_empty_byte = [1]u8{0};
    return ra8_rsip_sha256(data orelse &s_empty_byte, len, out);
}

fn blc_read_dev_enc_key(out_record: *ra8_dfu_enc_key_record_t) callconv(.c) ra8_err_t {
    if (!blc_opt_in_dev_key_get(out_record)) {
        return k_ra8_err_null_ptr;
    }
    return k_ra8_ok;
}

var s_blc_dev_provider: ra8_dfu_enc_key_provider_t = .{};

pub fn blc_decrypt_key_provider() callconv(.c) *const ra8_dfu_enc_key_provider_t {
    var probe = ra8_dfu_enc_key_record_t{};
    if (blc_opt_in_dev_key_get(&probe)) {
        mbedtls_platform_zeroize(&probe, @sizeOf(ra8_dfu_enc_key_record_t));
        if (s_blc_dev_provider.read_dev == null) {
            s_blc_dev_provider = ra8_dfu_enc_key_default_provider().*;
            s_blc_dev_provider.read_otp = null;
            s_blc_dev_provider.read_dev = &blc_read_dev_enc_key;
            s_blc_dev_provider.allow_dev = 1;
        }
        return &s_blc_dev_provider;
    }
    return ra8_dfu_enc_key_default_provider();
}

const k_blc_decrypt_crypto = ra8_dfu_decrypt_crypto_t{
    .ecdh_p256 = &blc_p256m_ecdh,
    .aes128_ctr = &blc_tfpsa_aes128_ctr,
    .sha256 = &blc_rsip_sha256_oneshot,
};

pub fn blc_decrypt_crypto_attach() callconv(.c) ra8_err_t {
    const crypto_err = ra8_dfu_decrypt_set_crypto(&k_blc_decrypt_crypto);
    if (crypto_err != k_ra8_ok) return crypto_err;
    var probe = ra8_dfu_enc_key_record_t{};
    if (blc_opt_in_dev_key_get(&probe)) {
        mbedtls_platform_zeroize(&probe, @sizeOf(ra8_dfu_enc_key_record_t));
        return ra8_dfu_decrypt_set_key_provider(blc_decrypt_key_provider());
    }
    return k_ra8_ok;
}
