const std = @import("std");
const ux_dcd = @import("ux_dcd_ra8_usb");
const core = @import("fw_core");
const if_api = @import("fw_if_api");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const crypto = @import("fw_crypto");
const rot = @import("ra8_rot");
const dfu = @import("ra8_dfu");
const dfu_dev = @import("ra8_dfu_device");
const tls = @import("fw_tls");
const usb_pal = @import("ra8_usb_pal");

const decrypt = @import("dfu_decrypt_crypto.zig");
const psa_rng = @import("psa_verify_rng.zig");

fn fw_tls_external_get_random(
    context: ?*anyopaque,
    output: ?[*]u8,
    output_size: usize,
    output_length: ?*usize,
) i32 {
    return psa_rng.fw_tls_external_get_random(context, output, output_size, output_length);
}

export fn mbedtls_ms_time() callconv(.c) u64 {
    return psa_rng.mbedtls_ms_time();
}

const Ra8Err = core.err.Err;
const k_ra8_ok: Ra8Err = core.err.ok;
const k_ra8_err_invalid_arg: Ra8Err = core.err.invalid_arg;
const k_ra8_err_not_found: Ra8Err = 0x0106;
const k_ra8_err_null_ptr: Ra8Err = core.err.null_ptr;

const Ra8DfuSlot = u8;
const k_ra8_dfu_slot_a: Ra8DfuSlot = 0;
const k_ra8_dfu_slot_b: Ra8DfuSlot = 1;

const Ra8DfuAction = u8;
const k_ra8_dfu_action_dfu: Ra8DfuAction = 0;
const k_ra8_dfu_action_jump_a: Ra8DfuAction = 1;
const k_ra8_dfu_action_jump_b: Ra8DfuAction = 2;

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

const k_ra8_board_usb_port_fs: u32 = 0;
const k_ra8_board_usb_role_device: u32 = 0;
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

const Ra8FlashCfg = extern struct {
    mrcfreq_mhz: u16,
    mrefreq_mhz: u8,
    prefetch_en: bool,
    ecc_encoder_enable: bool,
    ecc_decoder_enable: bool,
};
const Ra8WdtCfg = extern struct { timeout: u8, clock_div: u8, window_start: u8, window_end: u8, on_expiry: u8, stop_in_sleep: u8 };
const Ra8DfuBootPlan = extern struct {
    action: Ra8DfuAction = k_ra8_dfu_action_dfu,
    is_trial: bool = false,
    next_tries: u8 = 0,
    dfu_target: Ra8DfuSlot = k_ra8_dfu_slot_a,
};
const Ra8DfuImgHdr = extern struct { magic: u32 = 0, seq: u32 = 0, img_len: u32 = 0, img_crc32: u32 = 0, entry: u32 = 0, rsv0: u32 = 0, rsv1: u32 = 0, rsv2: u32 = 0 };
const Ra8DfuBootState = extern struct {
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
const Ra8RotTrailer = extern struct { magic: u32 = 0, version: u32 = 0, img_version: u32 = 0, body_len: u32 = 0, sig_len: u32 = 0, digest: [32]u8 = @splat(0), sig: [64]u8 = @splat(0) };
const FwPsaKeyAttr = extern struct { type: u16, alg: u16, usage: u32 };
const Ra8DfuBundleCrypto = extern struct {
    sha256_init: *const fn (?*anyopaque) callconv(.c) Ra8Err,
    sha256_update: *const fn (?*anyopaque, [*]const u8, u32) callconv(.c) Ra8Err,
    sha256_final: *const fn (?*anyopaque, [*]u8) callconv(.c) Ra8Err,
    ecdsa_verify: *const fn (?*anyopaque, u32, [*]const u8, [*]const u8, u32) callconv(.c) Ra8Err,
    ctx: ?*anyopaque = null,
};
const Ra8DfuBundleRollback = extern struct {
    read_floor: *const fn (?*anyopaque, *u32) callconv(.c) Ra8Err,
    commit_floor: *const fn (?*anyopaque, u32) callconv(.c) Ra8Err,
    ctx: ?*anyopaque = null,
};
const Ra8RotAntirollbackStore = extern struct {
    read: ?*const fn (*u32) callconv(.c) Ra8Err = null,
    commit: ?*const fn (u32) callconv(.c) Ra8Err = null,
};
const Ra8UsbDescDevice = extern struct {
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
const Ra8UsbDescDfu = extern struct {
    can_download: bool,
    can_upload: bool,
    manifestation_tolerant: bool,
    will_detach: bool,
    dfu_mode: bool,
    detach_timeout_ms: u16,
    transfer_bytes: u16,
    bcd_dfu: u16,
};
const Ra8UsbClass = extern struct { kind: u8, _pad0: u8 = 0, dfu: Ra8UsbDescDfu };
const Ra8UsbDeviceCfg = extern struct { desc: *const Ra8UsbDescDevice, classes: *const Ra8UsbClass, class_count: u8 };
const Ra8UsbDeviceFrameworks = extern struct {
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
const ux_dcd_ra8_usb_irq_reenable = ux_dcd.ux_dcd_ra8_usb_irq_reenable;
fn fw_tls_mem_init(buf: [*]u8, len: usize) void {
    tls.crypto_api.setExternalRandom(fw_tls_external_get_random);
    tls.crypto_api.fw_tls_mem_init(buf, len);
}
fn ra8_rot_root_public_key(out_bytes: *[*]const u8, out_len: *u32) Ra8Err {
    return rot.abi.ra8_rot_root_public_key(@ptrCast(out_bytes), out_len);
}
fn ra8_dfu_slot_valid(slot: Ra8DfuSlot) bool {
    return dfu.abi.ra8_dfu_slot_valid(@fromBackingInt(slot));
}
fn ra8_dfu_read_header(slot: Ra8DfuSlot, out_hdr: *Ra8DfuImgHdr) Ra8Err {
    return dfu.abi.ra8_dfu_read_header(@fromBackingInt(slot), @ptrCast(@alignCast(out_hdr)));
}
extern fn ra8_dfu_launch(base: usize, img_len: u32, entry: u32) void;
extern fn ra8_dfu_launch_trial(base: usize, img_len: u32, entry: u32) void;
fn ra8_dfu_boot_state_read(out_state: *Ra8DfuBootState) Ra8Err {
    return dfu.abi.ra8_dfu_boot_state_read(@ptrCast(@alignCast(out_state)));
}
fn ra8_dfu_boot_state_write(slot: Ra8DfuSlot, tries_left: u8, confirmed: bool, slot_seq: u32) Ra8Err {
    return dfu.abi.ra8_dfu_boot_state_write(slot, tries_left, confirmed, slot_seq);
}
fn ra8_dfu_boot_decide_trial(trig: bool, a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32, boot_state: ?*const Ra8DfuBootState, out_plan: *Ra8DfuBootPlan) Ra8Err {
    return dfu.abi.ra8_dfu_boot_decide_trial(trig, a_valid, a_seq, b_valid, b_seq, @ptrCast(@alignCast(boot_state)), @ptrCast(@alignCast(out_plan)));
}
fn ra8_dfu_set_bundle_hooks(crypto_hooks: *const Ra8DfuBundleCrypto, pubkey_handle: u32, rollback: *const Ra8DfuBundleRollback) Ra8Err {
    return dfu.abi.ra8_dfu_set_bundle_hooks(@ptrCast(@alignCast(crypto_hooks)), pubkey_handle, @ptrCast(@alignCast(rollback)));
}
const ra8_dfu_device_set_target = dfu_dev.setTarget;
const ra8_dfu_device_start = dfu_dev.start;
const ra8_dfu_device_worker_step = dfu_dev.workerStep;
const ra8_dfu_device_manifested = dfu_dev.manifested;
const ra8_dfu_device_block_writes = dfu_dev.blockWrites;
const ra8_dfu_device_image_len = dfu_dev.imageLen;
const ra8_dfu_device_committed = dfu_dev.committed;
const ra8_dfu_device_last_error = dfu_dev.lastError;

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
var s_dfu_target: Ra8DfuSlot = k_ra8_dfu_slot_a;
var s_dbg_dev_step: u32 = 0;
var s_dbg_dev_err: u32 = 0;
var s_dbg_enc_key_status: u32 = k_blc_dbg_unset;
export var g_blc_dfu_tick: u32 = 0;
var s_blc_psa_heap: [k_blc_psa_heap_bytes]u8 align(8) = @splat(0);
var s_blc_bundle_sha: hal.rsip.Sha256Ctx = std.mem.zeroes(hal.rsip.Sha256Ctx);
var s_device_thread_name: [10:0]u8 = "dfu_device".*;

const k_demo_usb_dev = Ra8UsbDescDevice{ .vid = 0x1209, .pid = 0x0019, .bcd_device = 0x0100, .manufacturer = "Brighton Sikarskie", .product = "RA8D2 DFU", .serial = "00000019", .langid = 0, .max_power_ma = 100, .self_powered = false, .remote_wakeup = false };
const k_demo_usb_dfu = Ra8UsbDescDfu{ .can_download = true, .can_upload = true, .manifestation_tolerant = true, .will_detach = false, .dfu_mode = true, .detach_timeout_ms = 255, .transfer_bytes = 64, .bcd_dfu = 0x0110 };

export fn SysTick_Handler() callconv(.c) void {
    core.time.onTick();
    if (@as(*const volatile bool, &s_tx_kernel_up).*) {
        _tx_timer_interrupt();
        ux_dcd_ra8_usb_irq_reenable();
    }
}

fn blc_nibble_to_hex(nibble: u32) u8 {
    if (nibble < k_blc_hex_digit_split) return '0' + @as(u8, @intCast(nibble));
    return 'A' + @as(u8, @intCast(nibble)) - k_blc_hex_digit_split;
}

fn blc_print(text: []const u8) Ra8Err {
    return hal.abi.ra8_sci_write_polling(k_blc_sci_channel, text.ptr, @intCast(@min(text.len, k_blc_print_cap)));
}

fn blc_print_hex(value: u32) Ra8Err {
    var out: [k_blc_hex_chars_u32]u8 = @splat(0);
    var i: u8 = 0;
    while (i < k_blc_hex_chars_u32) : (i += 1) {
        const shift: u5 = @intCast((k_blc_hex_chars_u32 - 1 - i) * k_blc_nibble_bits);
        out[i] = blc_nibble_to_hex((value >> shift) & k_blc_nibble_mask);
    }
    return hal.abi.ra8_sci_write_polling(k_blc_sci_channel, &out, k_blc_hex_chars_u32);
}

fn blc_panic_halt() noreturn {
    while (true) asm volatile ("wfi");
}

fn blc_route_usb_or_halt() void {
    if (board.usb.portInit(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) blc_panic_halt();
}

fn blc_arm_trial_watchdog_or_halt() void {
    const wdt_cfg = Ra8WdtCfg{ .timeout = k_ra8_wdt_timeout_16384, .clock_div = k_ra8_wdt_clkdiv_8192, .window_start = k_ra8_wdt_window_start_100, .window_end = k_ra8_wdt_window_end_0, .on_expiry = k_ra8_wdt_on_expiry_reset, .stop_in_sleep = k_ra8_wdt_sleep_keep_count };
    if (hal.abi.ra8_wdt_init(&wdt_cfg) != k_ra8_ok) blc_panic_halt();
}

fn blc_decide(out_plan: *Ra8DfuBootPlan, out_boot_seq: *u32) void {
    const trig_ptr: *volatile u32 = &g_dfu_trigger;
    const trig = trig_ptr.* == k_ra8_dfu_trigger_magic;
    trig_ptr.* = 0;
    const a_valid = ra8_dfu_slot_valid(k_ra8_dfu_slot_a);
    const b_valid = ra8_dfu_slot_valid(k_ra8_dfu_slot_b);
    var a_seq: u32 = 0;
    var b_seq: u32 = 0;
    _ = dfu.slots.seq(k_ra8_dfu_slot_a, &a_seq);
    _ = dfu.slots.seq(k_ra8_dfu_slot_b, &b_seq);
    var boot_state = Ra8DfuBootState{};
    const st_ptr: ?*const Ra8DfuBootState = if (ra8_dfu_boot_state_read(&boot_state) == k_ra8_ok) &boot_state else null;
    if (ra8_dfu_boot_decide_trial(trig, a_valid, a_seq, b_valid, b_seq, st_ptr, out_plan) != k_ra8_ok) {
        out_plan.* = .{};
        out_boot_seq.* = 0;
        return;
    }
    out_boot_seq.* = if (out_plan.action == k_ra8_dfu_action_jump_a) a_seq else if (out_plan.action == k_ra8_dfu_action_jump_b) b_seq else 0;
}

fn blc_boot_slot(slot: Ra8DfuSlot, is_trial: bool) void {
    var hdr = Ra8DfuImgHdr{};
    if (ra8_dfu_read_header(slot, &hdr) != k_ra8_ok) return;
    const base = dfu.slots.base(slot);
    if (is_trial) ra8_dfu_launch_trial(base, hdr.img_len, hdr.entry) else ra8_dfu_launch(base, hdr.img_len, hdr.entry);
}

fn blc_commit_confirmed_slot_floor() void {
    var boot_state = Ra8DfuBootState{};
    if (ra8_dfu_boot_state_read(&boot_state) != k_ra8_ok or boot_state.confirmed == 0) return;
    const slot = boot_state.trial_slot;
    if ((slot != k_ra8_dfu_slot_a and slot != k_ra8_dfu_slot_b) or !ra8_dfu_slot_valid(slot)) return;
    var hdr = Ra8DfuImgHdr{};
    if (ra8_dfu_read_header(slot, &hdr) != k_ra8_ok or !dfu.launch.isTargetValid(hdr.entry, hdr.img_len)) return;
    const base = dfu.slots.base(slot);
    const enc_max = k_ra8_dfu_img_max - k_ra8_dfu_enc_envelope_bytes - @sizeOf(Ra8RotTrailer);
    const base_ptr: *const anyopaque = @ptrFromInt(base);
    if (rot.abi.ra8_dfu_enc_classify_image(base_ptr, hdr.img_len) == k_ra8_dfu_img_kind_encrypted and hdr.img_len > enc_max) return;
    const run_buf: [*]u8 = @ptrFromInt(k_ra8_dfu_run_base);
    var img_ver: u32 = 0;
    const dec_err = rot.abi.ra8_dfu_decrypt_copy_and_verify(base_ptr, hdr.img_len, run_buf, hdr.img_len, null, &img_ver);
    rot.abi.ra8_dfu_decrypt_zeroize(run_buf, hdr.img_len);
    if (dec_err == k_ra8_ok) _ = rot.abi.ra8_rot_antirollback_verify(rot.abi.ra8_rot_antirollback_default_store(), img_ver);
}

fn blc_system_reset() noreturn {
    asm volatile ("dsb 0xF" ::: .{ .memory = true });
    @as(*volatile u32, @ptrFromInt(k_blc_scb_aircr_addr)).* = k_blc_aircr_sysreset;
    asm volatile ("dsb 0xF" ::: .{ .memory = true });
    while (true) asm volatile ("wfi");
}

fn blc_usb_build_frameworks() Ra8Err {
    const function = Ra8UsbClass{ .kind = k_ra8_usb_class_dfu, .dfu = k_demo_usb_dfu };
    const cfg = Ra8UsbDeviceCfg{ .desc = &k_demo_usb_dev, .classes = &function, .class_count = 1 };
    var fw = Ra8UsbDeviceFrameworks{ .device = &s_device_framework, .device_cap = s_device_framework.len, .strings = &s_string_framework, .strings_cap = s_string_framework.len, .langid = &s_language_id_framework, .langid_cap = s_language_id_framework.len };
    const composed = usb_pal.abi.ra8_usb_device_compose(&cfg, &fw);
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
            _ = dfu.slots.seq(s_dfu_target, &new_seq);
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
    const core_module = if_api.clock.Module{ .kind = k_fw_clock_module_core, .index = 0 };
    const console_uart_module = if_api.clock.Module{ .kind = k_fw_clock_module_uart, .index = k_ra8_board_clock_uart_console };
    if (hal.abi.ra8_cgc_init() != k_ra8_ok) blc_panic_halt();
    if (hal.abi.ra8_cgc_usbfs_clock_enable() != k_ra8_ok) blc_panic_halt();
    if (if_api.clock.rateFor(@ptrCast(board.clock.handle()), core_module, &cpuclk0_hz) != k_ra8_ok) blc_panic_halt();
    if (if_api.clock.rateFor(@ptrCast(board.clock.handle()), console_uart_module, &pclka_hz) != k_ra8_ok) blc_panic_halt();
    if (core.time.init(cpuclk0_hz) != k_ra8_ok) blc_panic_halt();
    if (hal.abi.ra8_pfs_route_peripheral(k_ra8_board_uart_console_pin_txd, k_ra8_psel_sci_async, "blc.txd8") != k_ra8_ok) blc_panic_halt();
    if (hal.abi.ra8_pfs_route_peripheral(k_ra8_board_uart_console_pin_rxd, k_ra8_psel_sci_async, "blc.rxd8") != k_ra8_ok) blc_panic_halt();
    const sci_cfg = hal.sci.Cfg{ .baud = k_blc_baud, .data_bits = k_ra8_sci_data_8, .parity = k_ra8_sci_parity_none, .stop_bits = k_ra8_sci_stop_1, .pclk_hz = pclka_hz };
    if (hal.abi.ra8_sci_init(k_blc_sci_channel, &sci_cfg) != k_ra8_ok) blc_panic_halt();
    if (board.leds.init(board.leds.led1) != k_ra8_ok) blc_panic_halt();
    const flash_cfg = Ra8FlashCfg{ .mrcfreq_mhz = k_blc_mrcfreq_mhz, .mrefreq_mhz = k_blc_mrefreq_mhz, .prefetch_en = true, .ecc_encoder_enable = true, .ecc_decoder_enable = true };
    if (hal.abi.ra8_flash_init(&flash_cfg) != k_ra8_ok) blc_panic_halt();
    fw_tls_mem_init(&s_blc_psa_heap, s_blc_psa_heap.len);
    if (crypto.abi.fw_crypto_init() != k_ra8_ok) blc_panic_halt();
    if (decrypt.blc_decrypt_crypto_attach() != k_ra8_ok) blc_panic_halt();
    blc_route_usb_or_halt();
}

fn blc_bundle_sha_init(ctx: ?*anyopaque) callconv(.c) Ra8Err {
    _ = ctx;
    return hal.rsip.sha256Init(&s_blc_bundle_sha);
}
fn blc_bundle_sha_update(ctx: ?*anyopaque, data: [*]const u8, len: u32) callconv(.c) Ra8Err {
    _ = ctx;
    return hal.rsip.sha256Update(&s_blc_bundle_sha, data[0..len]);
}
fn blc_bundle_sha_final(ctx: ?*anyopaque, out32: [*]u8) callconv(.c) Ra8Err {
    _ = ctx;
    return hal.rsip.sha256Final(&s_blc_bundle_sha, out32[0..32]);
}
fn blc_bundle_ecdsa_verify(ctx: ?*anyopaque, pubkey_handle: u32, digest32: [*]const u8, sig: [*]const u8, sig_len: u32) callconv(.c) Ra8Err {
    _ = ctx;
    _ = pubkey_handle;
    var pub_bytes: [*]const u8 = undefined;
    var pub_len: u32 = 0;
    var e = ra8_rot_root_public_key(&pub_bytes, &pub_len);
    if (e != k_ra8_ok) return e;
    const attr = FwPsaKeyAttr{ .type = k_ra8_psa_key_type_ecc_p256_pub, .alg = k_ra8_psa_alg_ecdsa_sha_256, .usage = k_ra8_psa_usage_verify };
    var key: ?*anyopaque = null;
    e = crypto.abi.fw_psa_key_import(&key, &attr, pub_bytes, pub_len);
    if (e != k_ra8_ok) return e;
    e = crypto.abi.fw_psa_verify_hash(key, @intCast(k_ra8_psa_alg_ecdsa_sha_256), digest32, 32, sig, sig_len);
    _ = crypto.abi.fw_psa_key_destroy(key);
    return e;
}
fn blc_bundle_read_floor(ctx: ?*anyopaque, out_floor: *u32) callconv(.c) Ra8Err {
    _ = ctx;
    const store: *const Ra8RotAntirollbackStore = @ptrCast(@alignCast(rot.abi.ra8_rot_antirollback_default_store()));
    const read_fn = store.read orelse return k_ra8_err_null_ptr;
    return read_fn(out_floor);
}
fn blc_bundle_commit_floor(ctx: ?*anyopaque, new_floor: u32) callconv(.c) Ra8Err {
    _ = ctx;
    const store: *const Ra8RotAntirollbackStore = @ptrCast(@alignCast(rot.abi.ra8_rot_antirollback_default_store()));
    const commit_fn = store.commit orelse return k_ra8_err_null_ptr;
    return commit_fn(new_floor);
}

const k_bundle_crypto = Ra8DfuBundleCrypto{ .sha256_init = &blc_bundle_sha_init, .sha256_update = &blc_bundle_sha_update, .sha256_final = &blc_bundle_sha_final, .ecdsa_verify = &blc_bundle_ecdsa_verify, .ctx = null };
const k_bundle_rollback = Ra8DfuBundleRollback{ .read_floor = &blc_bundle_read_floor, .commit_floor = &blc_bundle_commit_floor, .ctx = null };

fn blc_attach_bundle_hooks() void {
    if (ra8_dfu_set_bundle_hooks(&k_bundle_crypto, 1, &k_bundle_rollback) != k_ra8_ok) blc_panic_halt();
}

fn blc_probe_decryption_key() void {
    var slot = decrypt.Ra8DfuEncKeySlot{};
    const err = rot.abi.ra8_dfu_enc_key_load(decrypt.blc_decrypt_key_provider(), 0, &slot);
    const backend = slot.backend;
    s_dbg_enc_key_status = err;
    rot.abi.ra8_dfu_enc_key_zeroize(&slot);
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
    hal.isr.enableGlobals();
    _ = blc_print("\r\nra8d2 dfu-bootloader (immutable, 128K @ 0x02000000)\r\n");
    blc_probe_decryption_key();
    var plan = Ra8DfuBootPlan{};
    var boot_seq: u32 = 0;
    blc_decide(&plan, &boot_seq);
    s_dbg_action = plan.action;
    s_dbg_target = plan.dfu_target;
    s_dfu_target = plan.dfu_target;
    if (plan.action == k_ra8_dfu_action_jump_a or plan.action == k_ra8_dfu_action_jump_b) {
        const boot_slot: Ra8DfuSlot = if (plan.action == k_ra8_dfu_action_jump_a) k_ra8_dfu_slot_a else k_ra8_dfu_slot_b;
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
