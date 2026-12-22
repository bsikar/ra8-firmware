//! Key-vault + KAK + OTA bank-commit smoke demo.

const k_uart_chan: u8 = 8;
const k_console_baud: u32 = 115200;
const k_slot_a: u16 = 0;
const k_slot_b: u16 = 1;
const k_slot_bad: u16 = 64;
const k_kak_short: u16 = 16;
const k_kak_long: u16 = 32;
const k_kak_bad_len: u16 = 24;
const k_cfg_raw: u32 = 0xFFFFFFFF;
const k_fill_a: u8 = 0xA5;
const k_fill_b: u8 = 0x5A;
const k_fill_chal: u8 = 0x11;
const k_fill_kak: u8 = 0x77;
const k_fill_kak2: u8 = 0x8E;
const k_key_bytes: usize = 32;
const k_chal_bytes: usize = 32;
const k_digest_bytes: usize = 32;
const k_mac_key_bytes: usize = 32;
const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 259;
const k_ra8_err_invalid_state: u16 = 260;
const k_ra8_err_invalid_size: u16 = 261;
const k_ra8_err_not_supported: u16 = 263;
const k_ra8_err_no_data: u16 = 266;
const k_ra8_err_null_ptr: u16 = 1284;
const k_ra8_ota_bank_a: u8 = 0;
const k_ra8_ota_bank_b: u8 = 1;
const k_ra8_ota_bank_config_allowed: u32 = 3;

const ra8_err_t = u16;
const ra8_board_bringup_cfg_t = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_io_stream_t = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };

extern fn ra8_log_init() callconv(.c) void;
inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_console_stream(out: *ra8_io_stream_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_console_stream(out: *ra8_io_stream_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_console_stream(out));
}
extern fn ra8_io_log_attach(s: *ra8_io_stream_t) callconv(.c) ra8_err_t;
extern fn ra8_io_stream_puts(s: *ra8_io_stream_t, str: [*:0]const u8) callconv(.c) ra8_err_t;
extern fn ra8_sci_flush(channel: u8) callconv(.c) ra8_err_t;
extern fn fw_key_vault_init() callconv(.c) ra8_err_t;
extern fn fw_key_vault_store(slot: u16, key: ?[*]const u8) callconv(.c) ra8_err_t;
extern fn fw_key_vault_sha256_xor_challenge(slot: u16, challenge: ?[*]const u8, out: ?[*]u8) callconv(.c) ra8_err_t;
extern fn fw_key_vault_set_mac_key(key: ?[*]const u8, key_len: u16) callconv(.c) ra8_err_t;
extern fn fw_key_vault_load_mac_key(out: ?[*]u8, out_cap: u16, out_len: *u16) callconv(.c) ra8_err_t;
extern fn fw_ota_commit_reset() callconv(.c) ra8_err_t;
extern fn fw_ota_commit_swap_bank(target: u8) callconv(.c) ra8_err_t;
extern fn fw_ota_commit_pending(out_target: ?*u8) callconv(.c) ra8_err_t;
extern fn fw_ota_commit_set_bank_config(raw_value: u32) callconv(.c) ra8_err_t;
extern fn fw_ota_commit_get_bank_config(out_value: *u32) callconv(.c) ra8_err_t;

var s_uart: ra8_io_stream_t = .{};

fn printStr(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (x != y) return false;
    return true;
}

fn vaultEnabled() bool {
    return fw_key_vault_init() != k_ra8_err_not_supported;
}

fn checkVault() ra8_err_t {
    const key_a: [k_key_bytes]u8 = @splat(k_fill_a);
    const key_b: [k_key_bytes]u8 = @splat(k_fill_b);
    const challenge: [k_chal_bytes]u8 = @splat(k_fill_chal);
    var first: [k_digest_bytes]u8 = @splat(0);
    var repeat: [k_digest_bytes]u8 = @splat(0);
    var other: [k_digest_bytes]u8 = @splat(0);
    var err = fw_key_vault_init();
    if (err == k_ra8_err_not_supported) {
        const closed = fw_key_vault_store(k_slot_a, &key_a) == k_ra8_err_not_supported and
            fw_key_vault_sha256_xor_challenge(k_slot_a, &challenge, &first) == k_ra8_err_not_supported;
        return if (closed) k_ra8_ok else k_ra8_err_invalid_arg;
    }
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_store(k_slot_a, &key_a);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_store(k_slot_b, &key_b);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_sha256_xor_challenge(k_slot_a, &challenge, &first);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_sha256_xor_challenge(k_slot_a, &challenge, &repeat);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_sha256_xor_challenge(k_slot_b, &challenge, &other);
    if (err != k_ra8_ok) return err;
    return if (bytesEqual(&first, &repeat) and !bytesEqual(&first, &other)) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn checkGuards() ra8_err_t {
    const key: [k_key_bytes]u8 = @splat(k_fill_a);
    const challenge: [k_chal_bytes]u8 = @splat(k_fill_chal);
    var digest: [k_digest_bytes]u8 = @splat(0);
    const bad_slot = if (vaultEnabled()) k_ra8_err_invalid_arg else k_ra8_err_not_supported;
    const refused =
        fw_key_vault_store(k_slot_bad, &key) == bad_slot and
        fw_key_vault_store(k_slot_a, null) == k_ra8_err_null_ptr and
        fw_key_vault_sha256_xor_challenge(k_slot_bad, &challenge, &digest) == bad_slot and
        fw_key_vault_sha256_xor_challenge(k_slot_a, null, &digest) == k_ra8_err_null_ptr and
        fw_key_vault_sha256_xor_challenge(k_slot_a, &challenge, null) == k_ra8_err_null_ptr;
    return if (refused) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn checkKak() ra8_err_t {
    const kak_short: [k_mac_key_bytes]u8 = @splat(k_fill_kak);
    const kak_long: [k_mac_key_bytes]u8 = @splat(k_fill_kak2);
    var out: [k_mac_key_bytes]u8 = @splat(0);
    var out_len: u16 = 0;
    if (!vaultEnabled()) {
        const closed =
            fw_key_vault_set_mac_key(&kak_short, k_kak_short) == k_ra8_err_not_supported and
            fw_key_vault_set_mac_key(&kak_long, k_kak_bad_len) == k_ra8_err_not_supported and
            fw_key_vault_set_mac_key(null, k_kak_long) == k_ra8_err_null_ptr and
            fw_key_vault_load_mac_key(&out, out.len, &out_len) == k_ra8_err_not_supported and
            fw_key_vault_load_mac_key(null, out.len, &out_len) == k_ra8_err_null_ptr;
        return if (closed) k_ra8_ok else k_ra8_err_invalid_arg;
    }
    var err = fw_key_vault_set_mac_key(&kak_short, k_kak_short);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_load_mac_key(&out, out.len, &out_len);
    if (err != k_ra8_ok) return err;
    if (out_len != k_kak_short or !bytesEqual(out[0..k_kak_short], kak_short[0..k_kak_short])) return k_ra8_err_invalid_arg;
    err = fw_key_vault_set_mac_key(&kak_long, k_kak_long);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_load_mac_key(&out, out.len, &out_len);
    if (err != k_ra8_ok) return err;
    if (out_len != k_kak_long or !bytesEqual(out[0..k_kak_long], kak_long[0..k_kak_long])) return k_ra8_err_invalid_arg;
    const refused =
        fw_key_vault_set_mac_key(&kak_long, k_kak_bad_len) == k_ra8_err_invalid_arg and
        fw_key_vault_set_mac_key(null, k_kak_long) == k_ra8_err_null_ptr and
        fw_key_vault_load_mac_key(&out, k_kak_short, &out_len) == k_ra8_err_invalid_size and
        fw_key_vault_load_mac_key(null, out.len, &out_len) == k_ra8_err_null_ptr;
    return if (refused) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn checkOta() ra8_err_t {
    var err = fw_ota_commit_reset();
    if (err != k_ra8_ok) return err;
    var target: u8 = k_ra8_ota_bank_a;
    if (fw_ota_commit_pending(&target) != k_ra8_err_no_data) return k_ra8_err_invalid_arg;
    if (fw_ota_commit_pending(null) != k_ra8_err_null_ptr) return k_ra8_err_invalid_arg;
    const armed = fw_ota_commit_swap_bank(k_ra8_ota_bank_b);
    if (armed == k_ra8_err_not_supported) return k_ra8_ok;
    if (armed != k_ra8_ok) return armed;
    err = fw_ota_commit_pending(&target);
    if (err != k_ra8_ok or target != k_ra8_ota_bank_b) return k_ra8_err_invalid_arg;
    if (fw_ota_commit_swap_bank(k_ra8_ota_bank_a) != k_ra8_err_invalid_state) return k_ra8_err_invalid_arg;
    const wrote = fw_ota_commit_set_bank_config(k_cfg_raw);
    if (wrote == k_ra8_err_not_supported) return fw_ota_commit_reset();
    if (wrote != k_ra8_ok) return wrote;
    var read_back: u32 = 0;
    err = fw_ota_commit_get_bank_config(&read_back);
    if (err != k_ra8_ok) return err;
    if (read_back != k_ra8_ota_bank_config_allowed) return k_ra8_err_invalid_arg;
    err = fw_ota_commit_reset();
    if (err != k_ra8_ok) return err;
    return if (fw_ota_commit_pending(&target) == k_ra8_err_no_data) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn reportVerdict(label: [*:0]const u8, err: ra8_err_t, pass: *bool) void {
    printStr("secure_app_vault_demo: ");
    printStr(label);
    if (err == k_ra8_ok) {
        printStr(" PASS\r\n");
        return;
    }
    printStr(" FAIL\r\n");
    pass.* = false;
}

pub fn main() void {
    ra8_log_init();
    const bcfg = ra8_board_bringup_cfg_t{ .console_baud = k_console_baud };
    var bout = ra8_board_bringup_out_t{};
    const bringup_err = ra8_board_bringup(&bcfg, &bout);
    _ = ra8_board_console_stream(&s_uart);
    _ = ra8_io_log_attach(&s_uart);
    printStr("secure_app_vault_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        printStr("secure_app_vault_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(k_uart_chan);
        while (true) {}
    }
    var pass = true;
    reportVerdict("vault", checkVault(), &pass);
    reportVerdict("guards", checkGuards(), &pass);
    reportVerdict("kak", checkKak(), &pass);
    reportVerdict("ota", checkOta(), &pass);
    printStr(if (pass) "secure_app_vault_demo: ALL PASS\r\n" else "secure_app_vault_demo: ALL FAIL\r\n");
    _ = ra8_sci_flush(k_uart_chan);
    while (true) {}
}
