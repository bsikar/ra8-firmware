const decrypt = @import("dfu_decrypt_crypto.zig");
const psa_rng = @import("psa_verify_rng.zig");

export fn fw_tls_external_get_random(
    context: ?*anyopaque,
    output: ?[*]u8,
    output_size: usize,
    output_length: ?*usize,
) callconv(.c) i32 {
    return psa_rng.fw_tls_external_get_random(context, output, output_size, output_length);
}

export fn mbedtls_ms_time() callconv(.c) u64 {
    return psa_rng.mbedtls_ms_time();
}

export fn blc_decrypt_crypto_attach() callconv(.c) u16 {
    return decrypt.blc_decrypt_crypto_attach();
}

export fn blc_decrypt_key_provider() callconv(.c) *const decrypt.ra8_dfu_enc_key_provider_t {
    return decrypt.blc_decrypt_key_provider();
}

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_arg: ra8_err_t = 0x0103;
const k_ra8_err_not_found: ra8_err_t = 0x0106;
const k_ra8_err_null_ptr: ra8_err_t = 0x0504;

const ra8_board_led_t = i32;
const k_ra8_board_led1: ra8_board_led_t = 0;

const ra8_dfu_slot_t = u8;
const k_ra8_dfu_slot_a: ra8_dfu_slot_t = 0;
const k_ra8_dfu_slot_b: ra8_dfu_slot_t = 1;

const ra8_dfu_action_t = u8;
const k_ra8_dfu_action_dfu: ra8_dfu_action_t = 0;
const k_ra8_dfu_action_jump_a: ra8_dfu_action_t = 1;
const k_ra8_dfu_action_jump_b: ra8_dfu_action_t = 2;

const k_ra8_dfu_run_base: u32 = 0x22020000;
const k_ra8_dfu_img_max: u32 = 0x6EFE0;
const k_ra8_dfu_trigger_magic: u32 = 0xDF00B007;
const k_ra8_dfu_boot_state_default_tries: u8 = 3;
const k_ra8_dfu_enc_envelope_bytes: u32 = 148;
const k_ra8_dfu_enc_backend_dev_key: u8 = 3;
const k_ra8_dfu_img_kind_encrypted: u8 = 2;

const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;
const k_ra8_usb_class_dfu: u8 = 4;

const k_ra8_board_usb_port_fs: i32 = 0;
const k_ra8_board_usb_role_device: i32 = 0;
const k_ra8_board_uart_console_pin_txd: u16 = 0x0D02;
const k_ra8_board_uart_console_pin_rxd: u16 = 0x0D03;
const k_ra8_board_clock_uart_console: u8 = 3;
const k_ra8_psel_sci_async: u8 = 0x04;

const k_fw_clock_module_core: u8 = 1;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;
const k_ra8_sci_data_8: u8 = 8;

const k_ra8_psa_key_type_ecc_p256_pub: u16 = 4;
const k_ra8_psa_alg_ecdsa_sha_256: u16 = 3;
const k_ra8_psa_usage_verify: u32 = 2;

const k_ra8_wdt_timeout_16384: u8 = 0x3;
const k_ra8_wdt_clkdiv_8192: u8 = 0x8;
const k_ra8_wdt_window_start_100: u8 = 0x3;
const k_ra8_wdt_window_end_0: u8 = 0x3;
const k_ra8_wdt_on_expiry_reset: u8 = 1;
const k_ra8_wdt_sleep_keep_count: u8 = 0;

const k_tx_thread_size: u32 = 176;
const k_tx_no_time_slice: u32 = 0;
const k_tx_auto_start: u32 = 1;

const k_blc_thread_stack: u32 = 4096;
const k_blc_usbx_pool_bytes: u32 = 32768;
const k_blc_idle_ticks: u32 = 50;
const k_blc_baud: u32 = 115200;
const k_blc_sci_channel: u8 = 8;
const k_blc_print_cap: usize = 160;
const k_blc_dev_priority: u32 = 8;
const k_blc_mrcfreq_mhz: u16 = 250;
const k_blc_mrefreq_mhz: u8 = 125;

const k_blc_hex_chars_u32: u8 = 8;
const k_blc_nibble_bits: u5 = 4;
const k_blc_hex_digit_split: u8 = 10;
const k_blc_nibble_mask: u32 = 0xF;

const k_blc_scb_aircr_addr: usize = 0xE000ED0C;
const k_blc_aircr_sysreset: u32 = 0x05FA0004;
const k_blc_psa_heap_bytes: usize = 0x10000;
const k_blc_dbg_unset: u32 = 0xFFFFFFFF;

const fw_clock_module_t = extern struct { kind: u8, index: u8 };
const ra8_sci_cfg_t = extern struct { baud: u32, data_bits: u8, parity: u8, stop_bits: u8, pclk_hz: u32 };
const ra8_flash_cfg_t = extern struct {
    mrcfreq_mhz: u16,
    mrefreq_mhz: u8,
    prefetch_en: bool,
    ecc_encoder_enable: bool,
    ecc_decoder_enable: bool,
};
const ra8_wdt_cfg_t = extern struct { timeout: u8, clock_div: u8, window_start: u8, window_end: u8, on_expiry: u8, stop_in_sleep: u8 };
const ra8_dfu_boot_plan_t = extern struct {
    action: ra8_dfu_action_t = k_ra8_dfu_action_dfu,
    is_trial: bool = false,
    next_tries: u8 = 0,
    dfu_target: ra8_dfu_slot_t = k_ra8_dfu_slot_a,
};
const ra8_dfu_img_hdr_t = extern struct { magic: u32 = 0, seq: u32 = 0, img_len: u32 = 0, img_crc32: u32 = 0, entry: u32 = 0, rsv0: u32 = 0, rsv1: u32 = 0, rsv2: u32 = 0 };
const ra8_dfu_boot_state_t = extern struct {
    magic: u32 = 0,
    write_seq: u32 = 0,
    trial_slot: u8 = 0,
    tries_left: u8 = 0,
    confirmed: u8 = 0,
    reserved0: u8 = 0,
    slot_seq: u32 = 0,
    reserved1: u32 = 0,
    reserved2: u32 = 0,
    reserved3: u32 = 0,
    crc32: u32 = 0,
};
const ra8_rot_trailer_t = extern struct { magic: u32 = 0, version: u32 = 0, img_version: u32 = 0, body_len: u32 = 0, sig_len: u32 = 0, digest: [32]u8 = @splat(0), sig: [64]u8 = @splat(0) };
const fw_psa_key_attr_t = extern struct { type: u16, alg: u16, usage: u32 };
const ra8_rsip_sha256_ctx_t = extern struct { opaque_bytes: [112]u8 align(4) = @splat(0) };
const ra8_dfu_bundle_crypto_t = extern struct {
    sha256_init: *const fn (?*anyopaque) callconv(.c) ra8_err_t,
    sha256_update: *const fn (?*anyopaque, [*]const u8, u32) callconv(.c) ra8_err_t,
    sha256_final: *const fn (?*anyopaque, [*]u8) callconv(.c) ra8_err_t,
    ecdsa_verify: *const fn (?*anyopaque, u32, [*]const u8, [*]const u8, u32) callconv(.c) ra8_err_t,
    ctx: ?*anyopaque = null,
};
const ra8_dfu_bundle_rollback_t = extern struct {
    read_floor: *const fn (?*anyopaque, *u32) callconv(.c) ra8_err_t,
    commit_floor: *const fn (?*anyopaque, u32) callconv(.c) ra8_err_t,
    ctx: ?*anyopaque = null,
};
const ra8_rot_antirollback_store_t = extern struct {
    read: ?*const fn (*u32) callconv(.c) ra8_err_t = null,
    commit: ?*const fn (u32) callconv(.c) ra8_err_t = null,
};
const ra8_usb_desc_device_t = extern struct {
    vid: u16,
    pid: u16,
    bcd_device: u16,
    manufacturer: ?[*:0]const u8,
    product: ?[*:0]const u8,
    serial: ?[*:0]const u8,
    langid: u16,
    max_power_ma: u16,
    self_powered: bool,
    remote_wakeup: bool,
};
const ra8_usb_desc_dfu_t = extern struct {
    can_download: bool,
    can_upload: bool,
    manifestation_tolerant: bool,
    will_detach: bool,
    dfu_mode: bool,
    detach_timeout_ms: u16,
    transfer_bytes: u16,
    bcd_dfu: u16,
};
const ra8_usb_class_t = extern struct { kind: u8, _pad0: u8 = 0, dfu: ra8_usb_desc_dfu_t };
const ra8_usb_device_cfg_t = extern struct { desc: *const ra8_usb_desc_device_t, classes: *const ra8_usb_class_t, class_count: u8 };
const ra8_usb_device_frameworks_t = extern struct {
    device: [*]u8,
    device_cap: u32,
    device_len: u32 = 0,
    strings: [*]u8,
    strings_cap: u32,
    strings_len: u32 = 0,
    langid: [*]u8,
    langid_cap: u32,
    langid_len: u32 = 0,
};

extern fn ra8_time_on_tick() void;
extern fn _tx_timer_interrupt() void;
extern fn _tx_thread_sleep(ticks: u32) callconv(.c) u32;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _txe_thread_create(
    thread_ptr: *anyopaque,
    name_ptr: [*]u8,
    entry_function: *const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    tcb_bytes: u32,
) callconv(.c) u32;
extern fn ux_dcd_ra8_usb_irq_reenable() void;
extern fn ra8_board_clock() *const anyopaque;
extern fn fw_clock_rate_for(table: *const anyopaque, mod: fw_clock_module_t, out_hz: *u32) ra8_err_t;
extern fn ra8_cgc_init() ra8_err_t;
extern fn ra8_cgc_usbfs_clock_enable() ra8_err_t;
extern fn ra8_time_init(cpu_hz: u32) ra8_err_t;
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, name: [*:0]const u8) ra8_err_t;
extern fn ra8_sci_init(ch: u8, cfg: *const ra8_sci_cfg_t) ra8_err_t;
extern fn ra8_sci_write_polling(ch: u8, buf: [*]const u8, len: u32) ra8_err_t;
inline fn ra8_board_led_init(led: ra8_board_led_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_init(led: ra8_board_led_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_usb_port_init(port: i32, role: i32) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_usb_port_init(port: i32, role: i32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usb_port_init(port, role));
}
extern fn ra8_flash_init(cfg: *const ra8_flash_cfg_t) ra8_err_t;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_wdt_init(cfg: *const ra8_wdt_cfg_t) ra8_err_t;
extern fn fw_tls_mem_init(buf: [*]u8, len: usize) void;
extern fn fw_crypto_init() ra8_err_t;
extern fn fw_psa_key_import(out_key: *?*anyopaque, attr: *const fw_psa_key_attr_t, data: [*]const u8, len: usize) ra8_err_t;
extern fn fw_psa_verify_hash(key: ?*anyopaque, alg: u16, hash: [*]const u8, hash_len: usize, sig: [*]const u8, sig_len: usize) ra8_err_t;
extern fn fw_psa_key_destroy(key: ?*anyopaque) ra8_err_t;
extern fn ra8_rsip_sha256_init(ctx: *ra8_rsip_sha256_ctx_t) ra8_err_t;
extern fn ra8_rsip_sha256_update(ctx: *ra8_rsip_sha256_ctx_t, data: [*]const u8, len: u32) ra8_err_t;
extern fn ra8_rsip_sha256_final(ctx: *ra8_rsip_sha256_ctx_t, out32: [*]u8) ra8_err_t;
extern fn ra8_rot_root_public_key(out_bytes: *[*]const u8, out_len: *u32) ra8_err_t;
extern fn ra8_rot_antirollback_default_store() *const ra8_rot_antirollback_store_t;
extern fn ra8_rot_antirollback_verify(store: *const ra8_rot_antirollback_store_t, img_ver: u32) ra8_err_t;
extern fn ra8_dfu_slot_valid(slot: ra8_dfu_slot_t) bool;
extern fn ra8_dfu_slot_seq(slot: ra8_dfu_slot_t, out_seq: *u32) ra8_err_t;
extern fn ra8_dfu_slot_base(slot: ra8_dfu_slot_t) usize;
extern fn ra8_dfu_read_header(slot: ra8_dfu_slot_t, out_hdr: *ra8_dfu_img_hdr_t) ra8_err_t;
extern fn ra8_dfu_run_target_valid(entry: u32, img_len: u32) bool;
extern fn ra8_dfu_launch(base: usize, img_len: u32, entry: u32) void;
extern fn ra8_dfu_launch_trial(base: usize, img_len: u32, entry: u32) void;
extern fn ra8_dfu_boot_state_read(out_state: *ra8_dfu_boot_state_t) ra8_err_t;
extern fn ra8_dfu_boot_state_write(slot: ra8_dfu_slot_t, tries_left: u8, confirmed: bool, slot_seq: u32) ra8_err_t;
extern fn ra8_dfu_boot_decide_trial(trig: bool, a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32, boot_state: ?*const ra8_dfu_boot_state_t, out_plan: *ra8_dfu_boot_plan_t) ra8_err_t;
extern fn ra8_dfu_enc_classify_image(base: *const anyopaque, img_len: u32) u8;
extern fn ra8_dfu_decrypt_copy_and_verify(src: *const anyopaque, src_len: u32, dst: [*]u8, dst_cap: u32, out_len: ?*u32, out_img_ver: *u32) ra8_err_t;
extern fn ra8_dfu_decrypt_zeroize(buf: [*]u8, len: u32) void;
extern fn ra8_dfu_enc_key_load(provider: *const decrypt.ra8_dfu_enc_key_provider_t, slot_id: u32, out_slot: *decrypt.ra8_dfu_enc_key_slot_t) ra8_err_t;
extern fn ra8_dfu_enc_key_zeroize(slot: *decrypt.ra8_dfu_enc_key_slot_t) void;
extern fn ra8_dfu_set_bundle_hooks(crypto: *const ra8_dfu_bundle_crypto_t, pubkey_handle: u32, rollback: *const ra8_dfu_bundle_rollback_t) ra8_err_t;
extern fn ra8_usb_device_compose(cfg: *const ra8_usb_device_cfg_t, fw: *ra8_usb_device_frameworks_t) ra8_err_t;
extern fn ra8_dfu_device_set_target(slot: ra8_dfu_slot_t) void;
extern fn ra8_dfu_device_start(speed: u8, pool: [*]u8, pool_bytes: u32, dev_fw: [*]const u8, dev_fw_len: u32, str_fw: [*]const u8, str_fw_len: u32, lang_fw: [*]const u8, lang_fw_len: u32) ra8_err_t;
extern fn ra8_dfu_device_worker_step() ra8_err_t;
extern fn ra8_dfu_device_manifested() bool;
extern fn ra8_dfu_device_block_writes() u32;
extern fn ra8_dfu_device_image_len() u32;
extern fn ra8_dfu_device_committed() bool;
extern fn ra8_dfu_device_last_error() ra8_err_t;

var g_dfu_trigger: u32 linksection(".noinit") = undefined;
var s_tx_kernel_up: bool = false;
var s_device_thread: [k_tx_thread_size]u8 align(4) = @splat(0);
var s_device_stack: [k_blc_thread_stack]u8 align(8) = @splat(0);
var s_usbx_pool: [k_blc_usbx_pool_bytes]u8 align(8) = @splat(0);
var s_device_framework: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_device_framework_len: u32 = 0;
var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_string_framework_len: u32 = 0;
var s_language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_language_id_framework_len: u32 = 0;
var s_dbg_action: u32 = k_blc_dbg_unset;
var s_dbg_target: u32 = k_blc_dbg_unset;
var s_dfu_target: ra8_dfu_slot_t = k_ra8_dfu_slot_a;
var s_dbg_dev_step: u32 = 0;
var s_dbg_dev_err: u32 = 0;
var s_dbg_enc_key_status: u32 = k_blc_dbg_unset;
export var g_blc_dfu_tick: u32 = 0;
var s_blc_psa_heap: [k_blc_psa_heap_bytes]u8 align(8) = @splat(0);
var s_blc_bundle_sha: ra8_rsip_sha256_ctx_t = .{};
var s_device_thread_name: [10:0]u8 = "dfu_device".*;

const k_demo_usb_dev = ra8_usb_desc_device_t{ .vid = 0x1209, .pid = 0x0019, .bcd_device = 0x0100, .manufacturer = "Brighton Sikarskie", .product = "RA8D2 DFU", .serial = "00000019", .langid = 0, .max_power_ma = 100, .self_powered = false, .remote_wakeup = false };
const k_demo_usb_dfu = ra8_usb_desc_dfu_t{ .can_download = true, .can_upload = true, .manifestation_tolerant = true, .will_detach = false, .dfu_mode = true, .detach_timeout_ms = 255, .transfer_bytes = 64, .bcd_dfu = 0x0110 };

export fn SysTick_Handler() callconv(.c) void {
    ra8_time_on_tick();
    if (@as(*const volatile bool, &s_tx_kernel_up).*) {
        _tx_timer_interrupt();
        ux_dcd_ra8_usb_irq_reenable();
    }
}

fn blc_nibble_to_hex(nibble: u32) u8 {
    if (nibble < k_blc_hex_digit_split) return '0' + @as(u8, @intCast(nibble));
    return 'A' + @as(u8, @intCast(nibble)) - k_blc_hex_digit_split;
}

fn blc_print(text: []const u8) ra8_err_t {
    return ra8_sci_write_polling(k_blc_sci_channel, text.ptr, @intCast(@min(text.len, k_blc_print_cap)));
}

fn blc_print_hex(value: u32) ra8_err_t {
    var out: [k_blc_hex_chars_u32]u8 = @splat(0);
    var i: u8 = 0;
    while (i < k_blc_hex_chars_u32) : (i += 1) {
        const shift: u5 = @intCast((k_blc_hex_chars_u32 - 1 - i) * k_blc_nibble_bits);
        out[i] = blc_nibble_to_hex((value >> shift) & k_blc_nibble_mask);
    }
    return ra8_sci_write_polling(k_blc_sci_channel, &out, k_blc_hex_chars_u32);
}

fn blc_panic_halt() noreturn {
    while (true) asm volatile ("wfi");
}

fn blc_route_usb_or_halt() void {
    if (ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) blc_panic_halt();
}

fn blc_arm_trial_watchdog_or_halt() void {
    const wdt_cfg = ra8_wdt_cfg_t{ .timeout = k_ra8_wdt_timeout_16384, .clock_div = k_ra8_wdt_clkdiv_8192, .window_start = k_ra8_wdt_window_start_100, .window_end = k_ra8_wdt_window_end_0, .on_expiry = k_ra8_wdt_on_expiry_reset, .stop_in_sleep = k_ra8_wdt_sleep_keep_count };
    if (ra8_wdt_init(&wdt_cfg) != k_ra8_ok) blc_panic_halt();
}

fn blc_decide(out_plan: *ra8_dfu_boot_plan_t, out_boot_seq: *u32) void {
    const trig_ptr: *volatile u32 = &g_dfu_trigger;
    const trig = trig_ptr.* == k_ra8_dfu_trigger_magic;
    trig_ptr.* = 0;
    const a_valid = ra8_dfu_slot_valid(k_ra8_dfu_slot_a);
    const b_valid = ra8_dfu_slot_valid(k_ra8_dfu_slot_b);
    var a_seq: u32 = 0;
    var b_seq: u32 = 0;
    _ = ra8_dfu_slot_seq(k_ra8_dfu_slot_a, &a_seq);
    _ = ra8_dfu_slot_seq(k_ra8_dfu_slot_b, &b_seq);
    var boot_state = ra8_dfu_boot_state_t{};
    const st_ptr: ?*const ra8_dfu_boot_state_t = if (ra8_dfu_boot_state_read(&boot_state) == k_ra8_ok) &boot_state else null;
    if (ra8_dfu_boot_decide_trial(trig, a_valid, a_seq, b_valid, b_seq, st_ptr, out_plan) != k_ra8_ok) {
        out_plan.* = .{};
        out_boot_seq.* = 0;
        return;
    }
    out_boot_seq.* = if (out_plan.action == k_ra8_dfu_action_jump_a) a_seq else if (out_plan.action == k_ra8_dfu_action_jump_b) b_seq else 0;
}

fn blc_boot_slot(slot: ra8_dfu_slot_t, is_trial: bool) void {
    var hdr = ra8_dfu_img_hdr_t{};
    if (ra8_dfu_read_header(slot, &hdr) != k_ra8_ok) return;
    const base = ra8_dfu_slot_base(slot);
    if (is_trial) ra8_dfu_launch_trial(base, hdr.img_len, hdr.entry) else ra8_dfu_launch(base, hdr.img_len, hdr.entry);
}

fn blc_commit_confirmed_slot_floor() void {
    var boot_state = ra8_dfu_boot_state_t{};
    if (ra8_dfu_boot_state_read(&boot_state) != k_ra8_ok or boot_state.confirmed == 0) return;
    const slot = boot_state.trial_slot;
    if ((slot != k_ra8_dfu_slot_a and slot != k_ra8_dfu_slot_b) or !ra8_dfu_slot_valid(slot)) return;
    var hdr = ra8_dfu_img_hdr_t{};
    if (ra8_dfu_read_header(slot, &hdr) != k_ra8_ok or !ra8_dfu_run_target_valid(hdr.entry, hdr.img_len)) return;
    const base = ra8_dfu_slot_base(slot);
    const enc_max = k_ra8_dfu_img_max - k_ra8_dfu_enc_envelope_bytes - @sizeOf(ra8_rot_trailer_t);
    const base_ptr: *const anyopaque = @ptrFromInt(base);
    if (ra8_dfu_enc_classify_image(base_ptr, hdr.img_len) == k_ra8_dfu_img_kind_encrypted and hdr.img_len > enc_max) return;
    const run_buf: [*]u8 = @ptrFromInt(k_ra8_dfu_run_base);
    var img_ver: u32 = 0;
    const dec_err = ra8_dfu_decrypt_copy_and_verify(base_ptr, hdr.img_len, run_buf, hdr.img_len, null, &img_ver);
    ra8_dfu_decrypt_zeroize(run_buf, hdr.img_len);
    if (dec_err == k_ra8_ok) _ = ra8_rot_antirollback_verify(ra8_rot_antirollback_default_store(), img_ver);
}

fn blc_system_reset() noreturn {
    asm volatile ("dsb 0xF" ::: .{ .memory = true });
    @as(*volatile u32, @ptrFromInt(k_blc_scb_aircr_addr)).* = k_blc_aircr_sysreset;
    asm volatile ("dsb 0xF" ::: .{ .memory = true });
    while (true) asm volatile ("wfi");
}

fn blc_usb_build_frameworks() ra8_err_t {
    const function = ra8_usb_class_t{ .kind = k_ra8_usb_class_dfu, .dfu = k_demo_usb_dfu };
    const cfg = ra8_usb_device_cfg_t{ .desc = &k_demo_usb_dev, .classes = &function, .class_count = 1 };
    var fw = ra8_usb_device_frameworks_t{ .device = &s_device_framework, .device_cap = s_device_framework.len, .strings = &s_string_framework, .strings_cap = s_string_framework.len, .langid = &s_language_id_framework, .langid_cap = s_language_id_framework.len };
    const composed = ra8_usb_device_compose(&cfg, &fw);
    if (composed != k_ra8_ok) return composed;
    s_device_framework_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

fn blc_device_worker(arg: u32) callconv(.c) void {
    _ = arg;
    if (blc_usb_build_frameworks() != k_ra8_ok) {
        s_dbg_dev_err = k_ra8_err_invalid_arg;
        return;
    }
    const e = ra8_dfu_device_start(k_ra8_usb_speed_fs, &s_usbx_pool, s_usbx_pool.len, &s_device_framework, s_device_framework_len, &s_string_framework, s_string_framework_len, &s_language_id_framework, s_language_id_framework_len);
    if (e != k_ra8_ok) {
        s_dbg_dev_err = e;
        _ = blc_print("dfu-bootloader: FAIL device bring-up\r\n");
        return;
    }
    s_dbg_dev_step = 4;
    _ = blc_print("dfu-bootloader: DFU device up on USB-FS, awaiting DFU_DNLOAD...\r\n");
    var reported_manifest = false;
    while (true) {
        _ = ra8_dfu_device_worker_step();
        g_blc_dfu_tick += 1;
        if (!reported_manifest and ra8_dfu_device_manifested()) {
            reported_manifest = true;
            _ = blc_print("dfu-bootloader: manifest received, blocks=0x");
            _ = blc_print_hex(ra8_dfu_device_block_writes());
            _ = blc_print(" len=0x");
            _ = blc_print_hex(ra8_dfu_device_image_len());
            _ = blc_print("\r\n");
        }
        if (ra8_dfu_device_committed() and ra8_dfu_device_last_error() == k_ra8_ok) {
            var new_seq: u32 = 0;
            _ = ra8_dfu_slot_seq(s_dfu_target, &new_seq);
            if (ra8_dfu_boot_state_write(s_dfu_target, k_ra8_dfu_boot_state_default_tries, false, new_seq) != k_ra8_ok) {
                _ = blc_print("dfu-bootloader: WARN trial state write failed\r\n");
            }
            _ = blc_print("dfu-bootloader: image committed -- resetting into new slot\r\n");
            blc_system_reset();
        }
        _ = _tx_thread_sleep(k_blc_idle_ticks);
    }
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    s_tx_kernel_up = true;
    _ = _txe_thread_create(&s_device_thread, &s_device_thread_name, &blc_device_worker, 0, &s_device_stack, k_blc_thread_stack, k_blc_dev_priority, k_blc_dev_priority, k_tx_no_time_slice, k_tx_auto_start, k_tx_thread_size);
}

fn blc_setup_or_halt() void {
    var cpuclk0_hz: u32 = 0;
    var pclka_hz: u32 = 0;
    const core_module = fw_clock_module_t{ .kind = k_fw_clock_module_core, .index = 0 };
    const console_uart_module = fw_clock_module_t{ .kind = k_fw_clock_module_uart, .index = k_ra8_board_clock_uart_console };
    if (ra8_cgc_init() != k_ra8_ok) blc_panic_halt();
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) blc_panic_halt();
    if (fw_clock_rate_for(ra8_board_clock(), core_module, &cpuclk0_hz) != k_ra8_ok) blc_panic_halt();
    if (fw_clock_rate_for(ra8_board_clock(), console_uart_module, &pclka_hz) != k_ra8_ok) blc_panic_halt();
    if (ra8_time_init(cpuclk0_hz) != k_ra8_ok) blc_panic_halt();
    if (ra8_pfs_route_peripheral(k_ra8_board_uart_console_pin_txd, k_ra8_psel_sci_async, "blc.txd8") != k_ra8_ok) blc_panic_halt();
    if (ra8_pfs_route_peripheral(k_ra8_board_uart_console_pin_rxd, k_ra8_psel_sci_async, "blc.rxd8") != k_ra8_ok) blc_panic_halt();
    const sci_cfg = ra8_sci_cfg_t{ .baud = k_blc_baud, .data_bits = k_ra8_sci_data_8, .parity = k_ra8_sci_parity_none, .stop_bits = k_ra8_sci_stop_1, .pclk_hz = pclka_hz };
    if (ra8_sci_init(k_blc_sci_channel, &sci_cfg) != k_ra8_ok) blc_panic_halt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) blc_panic_halt();
    const flash_cfg = ra8_flash_cfg_t{ .mrcfreq_mhz = k_blc_mrcfreq_mhz, .mrefreq_mhz = k_blc_mrefreq_mhz, .prefetch_en = true, .ecc_encoder_enable = true, .ecc_decoder_enable = true };
    if (ra8_flash_init(&flash_cfg) != k_ra8_ok) blc_panic_halt();
    fw_tls_mem_init(&s_blc_psa_heap, s_blc_psa_heap.len);
    if (fw_crypto_init() != k_ra8_ok) blc_panic_halt();
    if (decrypt.blc_decrypt_crypto_attach() != k_ra8_ok) blc_panic_halt();
    blc_route_usb_or_halt();
}

fn blc_bundle_sha_init(ctx: ?*anyopaque) callconv(.c) ra8_err_t {
    _ = ctx;
    return ra8_rsip_sha256_init(&s_blc_bundle_sha);
}
fn blc_bundle_sha_update(ctx: ?*anyopaque, data: [*]const u8, len: u32) callconv(.c) ra8_err_t {
    _ = ctx;
    return ra8_rsip_sha256_update(&s_blc_bundle_sha, data, len);
}
fn blc_bundle_sha_final(ctx: ?*anyopaque, out32: [*]u8) callconv(.c) ra8_err_t {
    _ = ctx;
    return ra8_rsip_sha256_final(&s_blc_bundle_sha, out32);
}
fn blc_bundle_ecdsa_verify(ctx: ?*anyopaque, pubkey_handle: u32, digest32: [*]const u8, sig: [*]const u8, sig_len: u32) callconv(.c) ra8_err_t {
    _ = ctx;
    _ = pubkey_handle;
    var pub_bytes: [*]const u8 = undefined;
    var pub_len: u32 = 0;
    var e = ra8_rot_root_public_key(&pub_bytes, &pub_len);
    if (e != k_ra8_ok) return e;
    const attr = fw_psa_key_attr_t{ .type = k_ra8_psa_key_type_ecc_p256_pub, .alg = k_ra8_psa_alg_ecdsa_sha_256, .usage = k_ra8_psa_usage_verify };
    var key: ?*anyopaque = null;
    e = fw_psa_key_import(&key, &attr, pub_bytes, pub_len);
    if (e != k_ra8_ok) return e;
    e = fw_psa_verify_hash(key, k_ra8_psa_alg_ecdsa_sha_256, digest32, 32, sig, sig_len);
    _ = fw_psa_key_destroy(key);
    return e;
}
fn blc_bundle_read_floor(ctx: ?*anyopaque, out_floor: *u32) callconv(.c) ra8_err_t {
    _ = ctx;
    const store = ra8_rot_antirollback_default_store();
    const read_fn = store.read orelse return k_ra8_err_null_ptr;
    return read_fn(out_floor);
}
fn blc_bundle_commit_floor(ctx: ?*anyopaque, new_floor: u32) callconv(.c) ra8_err_t {
    _ = ctx;
    const store = ra8_rot_antirollback_default_store();
    const commit_fn = store.commit orelse return k_ra8_err_null_ptr;
    return commit_fn(new_floor);
}

const k_bundle_crypto = ra8_dfu_bundle_crypto_t{ .sha256_init = &blc_bundle_sha_init, .sha256_update = &blc_bundle_sha_update, .sha256_final = &blc_bundle_sha_final, .ecdsa_verify = &blc_bundle_ecdsa_verify, .ctx = null };
const k_bundle_rollback = ra8_dfu_bundle_rollback_t{ .read_floor = &blc_bundle_read_floor, .commit_floor = &blc_bundle_commit_floor, .ctx = null };

fn blc_attach_bundle_hooks() void {
    if (ra8_dfu_set_bundle_hooks(&k_bundle_crypto, 1, &k_bundle_rollback) != k_ra8_ok) blc_panic_halt();
}

fn blc_probe_decryption_key() void {
    var slot = decrypt.ra8_dfu_enc_key_slot_t{};
    const err = ra8_dfu_enc_key_load(decrypt.blc_decrypt_key_provider(), 0, &slot);
    const backend = slot.backend;
    s_dbg_enc_key_status = err;
    ra8_dfu_enc_key_zeroize(&slot);
    if (err == k_ra8_ok) {
        _ = blc_print(if (backend == k_ra8_dfu_enc_backend_dev_key) "dfu-bootloader: enc-key provisioned (dev)\r\n" else "dfu-bootloader: enc-key provisioned\r\n");
    } else if (err == k_ra8_err_not_found) {
        _ = blc_print("dfu-bootloader: enc-key unprovisioned\r\n");
    } else {
        _ = blc_print("dfu-bootloader: WARN enc-key fault 0x");
        _ = blc_print_hex(err);
        _ = blc_print("\r\n");
    }
}

pub fn main() noreturn {
    blc_setup_or_halt();
    ra8_isr_globals_enable();
    _ = blc_print("\r\nra8d2 dfu-bootloader (immutable, 128K @ 0x02000000)\r\n");
    blc_probe_decryption_key();
    var plan = ra8_dfu_boot_plan_t{};
    var boot_seq: u32 = 0;
    blc_decide(&plan, &boot_seq);
    s_dbg_action = plan.action;
    s_dbg_target = plan.dfu_target;
    s_dfu_target = plan.dfu_target;
    if (plan.action == k_ra8_dfu_action_jump_a or plan.action == k_ra8_dfu_action_jump_b) {
        const boot_slot: ra8_dfu_slot_t = if (plan.action == k_ra8_dfu_action_jump_a) k_ra8_dfu_slot_a else k_ra8_dfu_slot_b;
        var may_launch = true;
        if (plan.is_trial and ra8_dfu_boot_state_write(boot_slot, plan.next_tries, false, boot_seq) != k_ra8_ok) {
            _ = blc_print("dfu-bootloader: trial state write failed -- entering DFU\r\n");
            may_launch = false;
        }
        if (may_launch) {
            _ = blc_print(if (boot_slot == k_ra8_dfu_slot_a) "dfu-bootloader: Slot A" else "dfu-bootloader: Slot B");
            _ = blc_print(if (plan.is_trial) " (trial) -> copy-to-run @0x" else " -> copy-to-run @0x");
            _ = blc_print_hex(k_ra8_dfu_run_base);
            _ = blc_print("\r\n");
            if (plan.is_trial) {
                _ = blc_print("dfu-bootloader: arming trial watchdog\r\n");
                blc_arm_trial_watchdog_or_halt();
            }
            blc_boot_slot(boot_slot, plan.is_trial);
        }
    }
    blc_commit_confirmed_slot_floor();
    blc_attach_bundle_hooks();
    _ = blc_print("dfu-bootloader: no bootable slot -- entering DFU\r\n");
    ra8_dfu_device_set_target(plan.dfu_target);
    _tx_initialize_kernel_enter();
    blc_panic_halt();
}
