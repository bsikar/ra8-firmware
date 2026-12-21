const std = @import("std");
comptime {
    _ = @import("psa_kat.zig");
}

const k_ra8_ok: u32 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_kat_baud: u32 = 115200;
const k_kat_period_ms: u32 = 1000;
const k_kat_heap_bytes: usize = 0x10000;

const k_sha_len: usize = 32;
const k_gcm_key: usize = 16;
const k_gcm_nonce: usize = 12;
const k_gcm_pt: usize = 64;
const k_gcm_ct: usize = 80;
const k_ec_point: usize = 65;
const k_ec_sig: usize = 64;
const k_ec_coord: usize = 32;

const PSA_SUCCESS: i32 = 0;
const PSA_ERROR_INVALID_SIGNATURE: i32 = -149;
const PSA_ALG_SHA_256: u32 = 0x02000009;
const PSA_ALG_GCM: u32 = 0x05500200;
const PSA_ALG_ECDSA_SHA256: u32 = 0x06000609;
const PSA_KEY_TYPE_AES: u16 = 0x2400;
const PSA_KEY_TYPE_ECC_PUB_R1: u16 = 0x4112;
const PSA_KEY_USAGE_ENCRYPT: u32 = 0x00000100;
const PSA_KEY_USAGE_DECRYPT: u32 = 0x00000200;
const PSA_KEY_USAGE_VERIFY_HASH: u32 = 0x00002000;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const PsaKeyPolicy = extern struct {
    usage: u32 = 0,
    alg: u32 = 0,
    alg2: u32 = 0,
};

const PsaKeyAttributes = extern struct {
    type: u16 = 0,
    bits: u16 = 0,
    lifetime: u32 = 0,
    policy: PsaKeyPolicy = .{},
    id: u32 = 0,
};

extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn fw_tls_mem_init(buf: [*]u8, len: usize) callconv(.c) void;
extern fn fw_tls_crypto_init() callconv(.c) i32;
extern fn fw_tls_hash_compute(alg: u32, input: [*]const u8, input_len: usize, hash: [*]u8, hash_size: usize, hash_len: *usize) callconv(.c) i32;
extern fn fw_tls_key_import(attr: *const PsaKeyAttributes, data: [*]const u8, data_len: usize, key: *u32) callconv(.c) i32;
extern fn fw_tls_key_destroy(key: u32) callconv(.c) i32;
extern fn fw_tls_aead_encrypt(key: u32, alg: u32, nonce: [*]const u8, nonce_len: usize, ad: ?[*]const u8, ad_len: usize, pt: [*]const u8, pt_len: usize, ct: [*]u8, ct_size: usize, ct_len: *usize) callconv(.c) i32;
extern fn fw_tls_aead_decrypt(key: u32, alg: u32, nonce: [*]const u8, nonce_len: usize, ad: ?[*]const u8, ad_len: usize, ct: [*]const u8, ct_len: usize, pt: [*]u8, pt_size: usize, pt_len: *usize) callconv(.c) i32;
extern fn fw_tls_verify_hash(key: u32, alg: u32, hash: [*]const u8, hash_len: usize, sig: [*]const u8, sig_len: usize) callconv(.c) i32;

const k_kat_msg_ok = "psa crypto: KAT OK\r\n";
const k_kat_msg_fail = "psa crypto: KAT FAIL\r\n";
const k_kat_diag_boot = "psa: boot (console up)\r\n";
const k_kat_diag_init_fail = "psa: crypto_init FAIL\r\n";
const k_kat_diag_init_ok = "psa: crypto_init ok\r\n";

var s_kat_heap: [k_kat_heap_bytes]u8 = @splat(0);

fn hexNibble(c: u8) u8 {
    if (c >= 'a') return c - 'a' + 10;
    if (c >= 'A') return c - 'A' + 10;
    return c - '0';
}

fn unhex(hex: []const u8, out: []u8) void {
    for (0..out.len) |i| {
        out[i] = (hexNibble(hex[2 * i]) << 4) | hexNibble(hex[2 * i + 1]);
    }
}

fn katSha256() bool {
    var want: [k_sha_len]u8 = undefined;
    unhex("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", &want);
    var got: [k_sha_len]u8 = undefined;
    var got_len: usize = 0;
    const st = fw_tls_hash_compute(PSA_ALG_SHA_256, "abc", 3, &got, got.len, &got_len);
    return st == PSA_SUCCESS and got_len == k_sha_len and std.mem.eql(u8, &got, &want);
}

fn katAesGcm() bool {
    var key: [k_gcm_key]u8 = undefined;
    unhex("feffe9928665731c6d6a8f9467308308", &key);
    var nonce: [k_gcm_nonce]u8 = undefined;
    unhex("cafebabefacedbaddecaf888", &nonce);
    var pt: [k_gcm_pt]u8 = undefined;
    unhex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255", &pt);
    var want_ct: [k_gcm_ct]u8 = undefined;
    unhex("42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091473f59854d5c2af327cd64a62cf35abd2ba6fab4", &want_ct);

    var attr = PsaKeyAttributes{
        .type = PSA_KEY_TYPE_AES,
        .policy = .{
            .usage = PSA_KEY_USAGE_ENCRYPT | PSA_KEY_USAGE_DECRYPT,
            .alg = PSA_ALG_GCM,
        },
    };
    var kid: u32 = 0;
    if (fw_tls_key_import(&attr, &key, key.len, &kid) != PSA_SUCCESS) return false;
    defer _ = fw_tls_key_destroy(kid);

    var ct: [k_gcm_ct]u8 = undefined;
    var n: usize = 0;
    if (fw_tls_aead_encrypt(kid, PSA_ALG_GCM, &nonce, k_gcm_nonce, null, 0, &pt, k_gcm_pt, &ct, ct.len, &n) != PSA_SUCCESS) return false;
    if (n != k_gcm_ct or !std.mem.eql(u8, &ct, &want_ct)) return false;

    var dec: [k_gcm_pt]u8 = undefined;
    var dn: usize = 0;
    if (fw_tls_aead_decrypt(kid, PSA_ALG_GCM, &nonce, k_gcm_nonce, null, 0, &want_ct, k_gcm_ct, &dec, dec.len, &dn) != PSA_SUCCESS) return false;
    return dn == k_gcm_pt and std.mem.eql(u8, &dec, &pt);
}

fn katEcdsaP256() bool {
    var pub_key: [k_ec_point]u8 = undefined;
    pub_key[0] = 0x04;
    unhex("60FED4BA255A9D31C961EB74C6356D68C049B8923B61FA6CE669622E60F29FB6", pub_key[1..][0..k_ec_coord]);
    unhex("7903FE1008B8BC99A41AE9E95628BC64F2F1B20C2D7E9F5177A3C294D4462299", pub_key[1 + k_ec_coord ..][0..k_ec_coord]);

    var sig: [k_ec_sig]u8 = undefined;
    unhex("EFD48B2AACB6A8FD1140DD9CD45E81D69D2C877B56AAF991C34D0EA84EAF3716", sig[0..k_ec_coord]);
    unhex("F7CB1C942D657C41D436C7A1B6E29F65F3E900DBB9AFF4064DC4AB2F843ACDA8", sig[k_ec_coord..][0..k_ec_coord]);

    var hash: [k_sha_len]u8 = undefined;
    var hl: usize = 0;
    _ = fw_tls_hash_compute(PSA_ALG_SHA_256, "sample", 6, &hash, hash.len, &hl);

    var attr = PsaKeyAttributes{
        .type = PSA_KEY_TYPE_ECC_PUB_R1,
        .policy = .{
            .usage = PSA_KEY_USAGE_VERIFY_HASH,
            .alg = PSA_ALG_ECDSA_SHA256,
        },
    };
    var kid: u32 = 0;
    if (fw_tls_key_import(&attr, &pub_key, pub_key.len, &kid) != PSA_SUCCESS) return false;
    defer _ = fw_tls_key_destroy(kid);

    var ok = true;
    if (fw_tls_verify_hash(kid, PSA_ALG_ECDSA_SHA256, &hash, hash.len, &sig, sig.len) != PSA_SUCCESS) ok = false;
    sig[0] ^= 0x01;
    if (fw_tls_verify_hash(kid, PSA_ALG_ECDSA_SHA256, &hash, hash.len, &sig, sig.len) != PSA_ERROR_INVALID_SIGNATURE) ok = false;
    return ok;
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = k_kat_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    _ = ra8_board_uart_console_write(k_kat_diag_boot.ptr, k_kat_diag_boot.len);
    fw_tls_mem_init(&s_kat_heap, s_kat_heap.len);
    if (fw_tls_crypto_init() != PSA_SUCCESS) {
        _ = ra8_board_uart_console_write(k_kat_diag_init_fail.ptr, k_kat_diag_init_fail.len);
        panicHalt();
    }
    _ = ra8_board_uart_console_write(k_kat_diag_init_ok.ptr, k_kat_diag_init_ok.len);
}

pub export fn main() callconv(.c) void {
    setupOrHalt();
    ra8_isr_globals_enable();

    while (true) {
        var ok = true;
        if (!katSha256()) ok = false;
        if (!katAesGcm()) ok = false;
        if (!katEcdsaP256()) ok = false;
        if (ok) {
            _ = ra8_board_uart_console_write(k_kat_msg_ok.ptr, k_kat_msg_ok.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(k_kat_msg_fail.ptr, k_kat_msg_fail.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        ra8_delay_ms(k_kat_period_ms);
    }
}
