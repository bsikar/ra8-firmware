//! Key-vault + KAK + OTA bank-commit smoke demo.

const uart_chan: u8 = 8;
const console_baud_val: u32 = 115200;
const slot_a: u16 = 0;
const slot_b: u16 = 1;
const slot_bad: u16 = 64;
const kak_short_val: u16 = 16;
const kak_long_val: u16 = 32;
const kak_bad_len: u16 = 24;
const cfg_raw: u32 = 0xFFFFFFFF;
const fill_a: u8 = 0xA5;
const fill_b: u8 = 0x5A;
const fill_chal: u8 = 0x11;
const fill_kak: u8 = 0x77;
const fill_kak2: u8 = 0x8E;
const key_bytes: usize = 32;
const chal_bytes: usize = 32;
const digest_bytes: usize = 32;
const mac_key_bytes: usize = 32;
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

const Ra8Err = u16;
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8IoStream = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const sec_app = @import("fw_secure_app");

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
inline fn ra8_board_console_stream(out: *Ra8IoStream) Ra8Err {
    return board.console_stream.open(@ptrCast(out));
}
inline fn ra8_io_log_attach(s: *Ra8IoStream) Ra8Err {
    return io.abi.ra8_io_log_attach(@ptrCast(s));
}
inline fn ra8_io_stream_puts(s: *Ra8IoStream, str: [:0]const u8) Ra8Err {
    return io.abi.ra8_io_stream_puts(@ptrCast(s), str.ptr);
}
const ra8_sci_flush = hal.abi.ra8_sci_flush;
const fw_key_vault_init = sec_app.abi.fw_key_vault_init;
const fw_key_vault_store = sec_app.abi.fw_key_vault_store;
const fw_key_vault_sha256_xor_challenge = sec_app.abi.fw_key_vault_sha256_xor_challenge;
const fw_key_vault_set_mac_key = sec_app.abi.fw_key_vault_set_mac_key;
const fw_key_vault_load_mac_key = sec_app.abi.fw_key_vault_load_mac_key;
const fw_ota_commit_reset = sec_app.abi.fw_ota_commit_reset;
const fw_ota_commit_swap_bank = sec_app.abi.fw_ota_commit_swap_bank;
const fw_ota_commit_pending = sec_app.abi.fw_ota_commit_pending;
const fw_ota_commit_set_bank_config = sec_app.abi.fw_ota_commit_set_bank_config;
const fw_ota_commit_get_bank_config = sec_app.abi.fw_ota_commit_get_bank_config;

var uart: Ra8IoStream = .{};

fn printStr(text: [:0]const u8) void {
    _ = ra8_io_stream_puts(&uart, text);
}

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (x != y) return false;
    return true;
}

fn vaultEnabled() bool {
    return fw_key_vault_init() != k_ra8_err_not_supported;
}

fn checkVault() Ra8Err {
    const key_a: [key_bytes]u8 = @splat(fill_a);
    const key_b: [key_bytes]u8 = @splat(fill_b);
    const challenge: [chal_bytes]u8 = @splat(fill_chal);
    var first: [digest_bytes]u8 = @splat(0);
    var repeat: [digest_bytes]u8 = @splat(0);
    var other: [digest_bytes]u8 = @splat(0);
    var err = fw_key_vault_init();
    if (err == k_ra8_err_not_supported) {
        const closed = fw_key_vault_store(slot_a, &key_a) == k_ra8_err_not_supported and
            fw_key_vault_sha256_xor_challenge(slot_a, &challenge, &first) == k_ra8_err_not_supported;
        return if (closed) k_ra8_ok else k_ra8_err_invalid_arg;
    }
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_store(slot_a, &key_a);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_store(slot_b, &key_b);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_sha256_xor_challenge(slot_a, &challenge, &first);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_sha256_xor_challenge(slot_a, &challenge, &repeat);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_sha256_xor_challenge(slot_b, &challenge, &other);
    if (err != k_ra8_ok) return err;
    return if (bytesEqual(&first, &repeat) and !bytesEqual(&first, &other)) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn checkGuards() Ra8Err {
    const key: [key_bytes]u8 = @splat(fill_a);
    const challenge: [chal_bytes]u8 = @splat(fill_chal);
    var digest: [digest_bytes]u8 = @splat(0);
    const bad_slot = if (vaultEnabled()) k_ra8_err_invalid_arg else k_ra8_err_not_supported;
    const refused =
        fw_key_vault_store(slot_bad, &key) == bad_slot and
        fw_key_vault_store(slot_a, null) == k_ra8_err_null_ptr and
        fw_key_vault_sha256_xor_challenge(slot_bad, &challenge, &digest) == bad_slot and
        fw_key_vault_sha256_xor_challenge(slot_a, null, &digest) == k_ra8_err_null_ptr and
        fw_key_vault_sha256_xor_challenge(slot_a, &challenge, null) == k_ra8_err_null_ptr;
    return if (refused) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn checkKak() Ra8Err {
    const kak_short: [mac_key_bytes]u8 = @splat(fill_kak);
    const kak_long: [mac_key_bytes]u8 = @splat(fill_kak2);
    var out: [mac_key_bytes]u8 = @splat(0);
    var out_len: u16 = 0;
    if (!vaultEnabled()) {
        const closed =
            fw_key_vault_set_mac_key(&kak_short, kak_short_val) == k_ra8_err_not_supported and
            fw_key_vault_set_mac_key(&kak_long, kak_bad_len) == k_ra8_err_not_supported and
            fw_key_vault_set_mac_key(null, kak_long_val) == k_ra8_err_null_ptr and
            fw_key_vault_load_mac_key(&out, out.len, &out_len) == k_ra8_err_not_supported and
            fw_key_vault_load_mac_key(null, out.len, &out_len) == k_ra8_err_null_ptr;
        return if (closed) k_ra8_ok else k_ra8_err_invalid_arg;
    }
    var err = fw_key_vault_set_mac_key(&kak_short, kak_short_val);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_load_mac_key(&out, out.len, &out_len);
    if (err != k_ra8_ok) return err;
    if (out_len != kak_short_val or !bytesEqual(out[0..kak_short_val], kak_short[0..kak_short_val])) return k_ra8_err_invalid_arg;
    err = fw_key_vault_set_mac_key(&kak_long, kak_long_val);
    if (err != k_ra8_ok) return err;
    err = fw_key_vault_load_mac_key(&out, out.len, &out_len);
    if (err != k_ra8_ok) return err;
    if (out_len != kak_long_val or !bytesEqual(out[0..kak_long_val], kak_long[0..kak_long_val])) return k_ra8_err_invalid_arg;
    const refused =
        fw_key_vault_set_mac_key(&kak_long, kak_bad_len) == k_ra8_err_invalid_arg and
        fw_key_vault_set_mac_key(null, kak_long_val) == k_ra8_err_null_ptr and
        fw_key_vault_load_mac_key(&out, kak_short_val, &out_len) == k_ra8_err_invalid_size and
        fw_key_vault_load_mac_key(null, out.len, &out_len) == k_ra8_err_null_ptr;
    return if (refused) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn checkOta() Ra8Err {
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
    const wrote = fw_ota_commit_set_bank_config(cfg_raw);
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

fn reportVerdict(label: [:0]const u8, err: Ra8Err, pass: *bool) void {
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
    const bcfg = Ra8BoardBringupCfg{ .console_baud = console_baud_val };
    var bout = Ra8BoardBringupOut{};
    const bringup_err = ra8_board_bringup(&bcfg, &bout);
    _ = ra8_board_console_stream(&uart);
    _ = ra8_io_log_attach(&uart);
    printStr("secure_app_vault_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        printStr("secure_app_vault_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(uart_chan);
        while (true) {}
    }
    var pass = true;
    reportVerdict("vault", checkVault(), &pass);
    reportVerdict("guards", checkGuards(), &pass);
    reportVerdict("kak", checkKak(), &pass);
    reportVerdict("ota", checkOta(), &pass);
    printStr(if (pass) "secure_app_vault_demo: ALL PASS\r\n" else "secure_app_vault_demo: ALL FAIL\r\n");
    _ = ra8_sci_flush(uart_chan);
    while (true) {}
}
