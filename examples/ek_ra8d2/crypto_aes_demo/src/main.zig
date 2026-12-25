const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const crypto = @import("fw_crypto");

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_invalid_size: u16 = core.err.invalid_size;
const k_ra8_err_crc_mismatch: u16 = 0x405;

const k_ra8_psa_gcm_nonce_len: usize = 12;
const k_ra8_psa_gcm_tag_len: usize = 16;
const k_ra8_psa_key_type_aes: u8 = 1;
const k_ra8_psa_alg_aes_gcm: u8 = 2;
const k_aes_demo_usage_aead: u32 = 0x04 | 0x08;

const k_aes_demo_baud: u32 = 115200;
const k_aes_demo_period_ms: u32 = 1000;
const k_aes_demo_plain_bytes: usize = 8;

const Ra8PsaKeyAttr = extern struct {
    type: u8,
    alg: u8,
    usage: u32,
};

const s_key = [_]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,
};
const s_nonce = [_]u8{ 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xAB };
const s_plain = "RA8D2_OK";
const s_aad = "AEAD";
const s_msg_ok = "aes: round-trip OK\r\n";
const s_msg_fail = "aes: round-trip FAIL\r\n";

// Native Zig module imports above replace all extern declarations.

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = k_aes_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bringup_out: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (crypto.abi.fw_crypto_init() != k_ra8_ok) panicHalt();
}

fn oneRoundTrip() u16 {
    const attr: Ra8PsaKeyAttr = .{
        .type = k_ra8_psa_key_type_aes,
        .alg = k_ra8_psa_alg_aes_gcm,
        .usage = k_aes_demo_usage_aead,
    };
    var key: ?*anyopaque = null;
    var err = crypto.abi.fw_psa_key_import(&key, &attr, &s_key, s_key.len);
    if (err != k_ra8_ok) return err;
    defer _ = crypto.abi.fw_psa_key_destroy(key);

    var ct: [k_aes_demo_plain_bytes + k_ra8_psa_gcm_tag_len]u8 = @splat(0);
    var ct_len: usize = 0;
    err = crypto.abi.fw_psa_aead_encrypt(
        key,
        k_ra8_psa_alg_aes_gcm,
        &s_nonce,
        k_ra8_psa_gcm_nonce_len,
        s_aad.ptr,
        s_aad.len,
        s_plain.ptr,
        s_plain.len,
        &ct,
        ct.len,
        &ct_len,
    );
    if (err != k_ra8_ok) return err;

    var recovered: [k_aes_demo_plain_bytes]u8 = @splat(0);
    var rec_len: usize = 0;
    err = crypto.abi.fw_psa_aead_decrypt(
        key,
        k_ra8_psa_alg_aes_gcm,
        &s_nonce,
        k_ra8_psa_gcm_nonce_len,
        s_aad.ptr,
        s_aad.len,
        &ct,
        ct_len,
        &recovered,
        recovered.len,
        &rec_len,
    );
    if (err != k_ra8_ok) return err;
    if (rec_len != k_aes_demo_plain_bytes) return k_ra8_err_invalid_size;
    for (s_plain, 0..) |b, i| {
        if (recovered[i] != b) return k_ra8_err_crc_mismatch;
    }
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        if (oneRoundTrip() == k_ra8_ok) {
            _ = board.console.write(s_msg_ok);
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write(s_msg_fail);
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(k_aes_demo_period_ms);
    }
}
