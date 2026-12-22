const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_size: u16 = 0x105;
const k_ra8_err_crc_mismatch: u16 = 0x405;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_ra8_psa_gcm_nonce_len: usize = 12;
const k_ra8_psa_gcm_tag_len: usize = 16;
const k_ra8_psa_key_type_aes: u8 = 1;
const k_ra8_psa_alg_aes_gcm: u8 = 2;
const k_aes_demo_usage_aead: u32 = 0x04 | 0x08;

const k_aes_demo_baud: u32 = 115200;
const k_aes_demo_period_ms: u32 = 1000;
const k_aes_demo_plain_bytes: usize = 8;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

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

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn fw_crypto_init() callconv(.c) u16;
extern fn fw_psa_key_import(out_handle: *?*anyopaque, attr: *const Ra8PsaKeyAttr, raw: [*]const u8, raw_len: usize) callconv(.c) u16;
extern fn fw_psa_key_destroy(handle: ?*anyopaque) callconv(.c) u16;
extern fn fw_psa_aead_encrypt(
    handle: ?*anyopaque,
    alg: u8,
    nonce: [*]const u8,
    nonce_len: usize,
    aad: [*]const u8,
    aad_len: usize,
    plain: [*]const u8,
    plain_len: usize,
    out: [*]u8,
    out_cap: usize,
    out_len: *usize,
) callconv(.c) u16;
extern fn fw_psa_aead_decrypt(
    handle: ?*anyopaque,
    alg: u8,
    nonce: [*]const u8,
    nonce_len: usize,
    aad: [*]const u8,
    aad_len: usize,
    cipher: [*]const u8,
    cipher_len: usize,
    out: [*]u8,
    out_cap: usize,
    out_len: *usize,
) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = k_aes_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (fw_crypto_init() != k_ra8_ok) panicHalt();
}

fn oneRoundTrip() u16 {
    const attr: Ra8PsaKeyAttr = .{
        .type = k_ra8_psa_key_type_aes,
        .alg = k_ra8_psa_alg_aes_gcm,
        .usage = k_aes_demo_usage_aead,
    };
    var key: ?*anyopaque = null;
    var err = fw_psa_key_import(&key, &attr, &s_key, s_key.len);
    if (err != k_ra8_ok) return err;
    defer _ = fw_psa_key_destroy(key);

    var ct: [k_aes_demo_plain_bytes + k_ra8_psa_gcm_tag_len]u8 = @splat(0);
    var ct_len: usize = 0;
    err = fw_psa_aead_encrypt(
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
    err = fw_psa_aead_decrypt(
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
    ra8_isr_globals_enable();

    while (true) {
        if (oneRoundTrip() == k_ra8_ok) {
            _ = ra8_board_uart_console_write(s_msg_ok.ptr, s_msg_ok.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(s_msg_fail.ptr, s_msg_fail.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        ra8_delay_ms(k_aes_demo_period_ms);
    }
}
