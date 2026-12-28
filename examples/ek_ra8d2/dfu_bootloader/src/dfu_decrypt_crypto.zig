const core = @import("fw_core");
const hal = @import("ra8_hal");
const rot = @import("ra8_rot");
const tls = @import("fw_tls");

const Ra8Err = core.err.Err;
const k_ra8_ok: Ra8Err = core.err.ok;
const k_ra8_err_hw_error: Ra8Err = 0x0204;
const k_ra8_err_null_ptr: Ra8Err = core.err.null_ptr;
const k_ra8_err_validation_failed: Ra8Err = 0x0501;

const P256_SUCCESS: i32 = 0;
const P256_INVALID_PUBKEY: i32 = -2;
const P256_INVALID_PRIVKEY: i32 = -3;

const k_blc_aes128_bits: u32 = 128;
const k_blc_sec1_tag_idx: usize = 0;
const k_blc_sec1_xy_offset: usize = 1;
const k_blc_sec1_uncompressed_tag: u8 = 0x04;
const k_ra8_dfu_enc_nonce_iv_bytes: usize = 16;

pub const Ra8DfuEncKeyRecord = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    flags: u32 = 0,
    key_id: u32 = 0,
    priv_scalar: [32]u8 = @splat(0),
    pub_fingerprint: [12]u8 = @splat(0),
    crc32: u32 = 0,
};

pub const Ra8DfuEncKeySlot = extern struct {
    backend: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
    key_id: u32 = 0,
    flags: u32 = 0,
    priv_scalar: [32]u8 = @splat(0),
    pub_fingerprint: [12]u8 = @splat(0),
};

const Ra8DfuEncKeyReadRsipFn = *const fn (u32, *Ra8DfuEncKeySlot) callconv(.c) Ra8Err;
const Ra8DfuEncKeyReadOtpFn = *const fn (*Ra8DfuEncKeyRecord) callconv(.c) Ra8Err;
const Ra8DfuEncKeyReadDevFn = *const fn (*Ra8DfuEncKeyRecord) callconv(.c) Ra8Err;

pub const Ra8DfuEncKeyProvider = extern struct {
    read_rsip: ?Ra8DfuEncKeyReadRsipFn = null,
    read_otp: ?Ra8DfuEncKeyReadOtpFn = null,
    read_dev: ?Ra8DfuEncKeyReadDevFn = null,
    allow_dev: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
};

const Ra8DfuDecryptEcdhFn = *const fn (?[*]const u8, ?[*]const u8, ?[*]u8) callconv(.c) Ra8Err;
const Ra8DfuDecryptAesCtrFn = *const fn (?[*]const u8, ?[*]const u8, ?[*]const u8, ?[*]u8, u32) callconv(.c) Ra8Err;
const Ra8DfuDecryptSha256Fn = *const fn (?[*]const u8, u32, ?[*]u8) callconv(.c) Ra8Err;

const Ra8DfuDecryptCrypto = extern struct {
    ecdh_p256: Ra8DfuDecryptEcdhFn,
    aes128_ctr: Ra8DfuDecryptAesCtrFn,
    sha256: Ra8DfuDecryptSha256Fn,
};

const mbedtls_aes_context = extern struct {
    opaque_bytes: [256]u8 align(4) = @splat(0),
};

const fw_tls_p256_ecdh_shared = tls.crypto_api.fw_tls_p256_ecdh_shared;
fn fw_tls_aes_init(ctx: *mbedtls_aes_context) void {
    tls.crypto_api.fw_tls_aes_init(@ptrCast(@alignCast(ctx)));
}
fn fw_tls_aes_free(ctx: *mbedtls_aes_context) void {
    tls.crypto_api.fw_tls_aes_free(@ptrCast(@alignCast(ctx)));
}
fn fw_tls_aes_setkey_enc(ctx: *mbedtls_aes_context, key: [*]const u8, keybits: u32) i32 {
    return tls.crypto_api.fw_tls_aes_setkey_enc(@ptrCast(@alignCast(ctx)), key, keybits);
}
fn fw_tls_aes_crypt_ctr(
    ctx: *mbedtls_aes_context,
    length: usize,
    nc_off: *usize,
    nonce_counter: *[16]u8,
    stream_block: *[16]u8,
    input: [*]const u8,
    output: [*]u8,
) i32 {
    return tls.crypto_api.fw_tls_aes_crypt_ctr(@ptrCast(@alignCast(ctx)), length, nc_off, nonce_counter, stream_block, input, output);
}
const fw_tls_zeroize = tls.crypto_api.fw_tls_zeroize;
fn ra8_dfu_decrypt_set_crypto(crypto: *const Ra8DfuDecryptCrypto) Ra8Err {
    return rot.abi.ra8_dfu_decrypt_set_crypto(@ptrCast(@alignCast(crypto)));
}
fn ra8_dfu_decrypt_set_key_provider(provider: *const Ra8DfuEncKeyProvider) Ra8Err {
    return rot.abi.ra8_dfu_decrypt_set_key_provider(@ptrCast(@alignCast(provider)));
}
const OptInDevKeyFn = *const fn (*Ra8DfuEncKeyRecord) callconv(.c) bool;

fn blc_opt_in_dev_key_get(out_record: *Ra8DfuEncKeyRecord) bool {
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
) callconv(.c) Ra8Err {
    const priv = priv_scalar32 orelse return k_ra8_err_null_ptr;
    const peer = peer_pubkey65 orelse return k_ra8_err_null_ptr;
    const out = out_shared32 orelse return k_ra8_err_null_ptr;
    if (peer[k_blc_sec1_tag_idx] != k_blc_sec1_uncompressed_tag) {
        return k_ra8_err_validation_failed;
    }
    const rc = fw_tls_p256_ecdh_shared(out, priv, peer + k_blc_sec1_xy_offset);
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
) callconv(.c) Ra8Err {
    const k = key16 orelse return k_ra8_err_null_ptr;
    const iv = iv16 orelse return k_ra8_err_null_ptr;
    const src = in orelse return k_ra8_err_null_ptr;
    const dst = out orelse return k_ra8_err_null_ptr;
    if (len == 0) return k_ra8_ok;

    var ctx = mbedtls_aes_context{};
    fw_tls_aes_init(&ctx);

    var nonce_ctr: [k_ra8_dfu_enc_nonce_iv_bytes]u8 = @splat(0);
    var stream_block: [k_ra8_dfu_enc_nonce_iv_bytes]u8 = @splat(0);
    @memcpy(&nonce_ctr, iv[0..k_ra8_dfu_enc_nonce_iv_bytes]);

    var nc_off: usize = 0;
    var rc = fw_tls_aes_setkey_enc(&ctx, k, k_blc_aes128_bits);
    if (rc == 0) {
        rc = fw_tls_aes_crypt_ctr(&ctx, len, &nc_off, &nonce_ctr, &stream_block, src, dst);
    }

    fw_tls_zeroize(&stream_block, stream_block.len);
    fw_tls_zeroize(&nonce_ctr, nonce_ctr.len);
    fw_tls_aes_free(&ctx);

    return if (rc == 0) k_ra8_ok else k_ra8_err_hw_error;
}

fn blc_rsip_sha256_oneshot(data: ?[*]const u8, len: u32, out32: ?[*]u8) callconv(.c) Ra8Err {
    const out = out32 orelse return k_ra8_err_null_ptr;
    const s_empty_byte = [1]u8{0};
    return hal.abi.ra8_rsip_sha256(data orelse &s_empty_byte, len, out);
}

fn blc_read_dev_enc_key(out_record: *Ra8DfuEncKeyRecord) callconv(.c) Ra8Err {
    if (!blc_opt_in_dev_key_get(out_record)) {
        return k_ra8_err_null_ptr;
    }
    return k_ra8_ok;
}

var s_blc_dev_provider: Ra8DfuEncKeyProvider = .{};

fn defaultKeyProvider() *const Ra8DfuEncKeyProvider {
    return @ptrCast(@alignCast(rot.abi.ra8_dfu_enc_key_default_provider()));
}

pub fn blc_decrypt_key_provider() callconv(.c) *const Ra8DfuEncKeyProvider {
    var probe = Ra8DfuEncKeyRecord{};
    if (blc_opt_in_dev_key_get(&probe)) {
        fw_tls_zeroize(&probe, @sizeOf(Ra8DfuEncKeyRecord));
        if (s_blc_dev_provider.read_dev == null) {
            s_blc_dev_provider = defaultKeyProvider().*;
            s_blc_dev_provider.read_otp = null;
            s_blc_dev_provider.read_dev = &blc_read_dev_enc_key;
            s_blc_dev_provider.allow_dev = 1;
        }
        return &s_blc_dev_provider;
    }
    return defaultKeyProvider();
}

const k_blc_decrypt_crypto = Ra8DfuDecryptCrypto{
    .ecdh_p256 = &blc_p256m_ecdh,
    .aes128_ctr = &blc_tfpsa_aes128_ctr,
    .sha256 = &blc_rsip_sha256_oneshot,
};

pub fn blc_decrypt_crypto_attach() callconv(.c) Ra8Err {
    const crypto_err = ra8_dfu_decrypt_set_crypto(&k_blc_decrypt_crypto);
    if (crypto_err != k_ra8_ok) return crypto_err;
    var probe = Ra8DfuEncKeyRecord{};
    if (blc_opt_in_dev_key_get(&probe)) {
        fw_tls_zeroize(&probe, @sizeOf(Ra8DfuEncKeyRecord));
        return ra8_dfu_decrypt_set_key_provider(blc_decrypt_key_provider());
    }
    return k_ra8_ok;
}
