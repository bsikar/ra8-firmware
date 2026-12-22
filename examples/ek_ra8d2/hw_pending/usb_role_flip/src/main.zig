// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! USB runtime role-flip self-loop application.

const steps = @import("usb_role_flip_steps.zig");
comptime {
    _ = steps;
}

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_state: ra8_err_t = 260;

const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led2: u32 = 2;

const k_ra8_usb_desc_framework_bytes_max: usize = 128;
const k_ra8_usb_desc_strings_bytes_max: usize = 204;
const k_ra8_usb_desc_langid_bytes: usize = 2;
const k_ra8_usb_class_dfu: u8 = 4;
const k_ux_success: u32 = 0;

const k_phase_boot: u32 = 0;
const k_phase_cfg_a: u32 = 1;
const k_phase_teardown1: u32 = 2;
const k_phase_cfg_b: u32 = 3;
const k_phase_teardown2: u32 = 4;
const k_phase_pass: u32 = 5;

const k_flip_baud: u32 = 115200;
const k_flip_settle_ms: u32 = 50;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const ra8_usb_desc_device_t = extern struct {
    vid: u16 = 0,
    pid: u16 = 0,
    bcd_device: u16 = 0,
    manufacturer: ?[*:0]const u8 = null,
    product: ?[*:0]const u8 = null,
    serial: ?[*:0]const u8 = null,
    langid: u16 = 0,
    max_power_ma: u16 = 0,
    self_powered: bool = false,
    remote_wakeup: bool = false,
};

const ra8_usb_desc_dfu_t = extern struct {
    can_download: bool = false,
    can_upload: bool = false,
    manifestation_tolerant: bool = false,
    will_detach: bool = false,
    dfu_mode: bool = false,
    detach_timeout_ms: u16 = 0,
    transfer_bytes: u16 = 0,
    bcd_dfu: u16 = 0,
};

const ra8_usb_desc_cdc_acm_t = extern struct {
    notify_ep: u8 = 0,
    notify_bytes: u16 = 0,
    notify_interval_ms: u8 = 0,
    out_ep: u8 = 0,
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const ra8_usb_desc_hid_t = extern struct {
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    poll_interval_ms: u8 = 0,
    report_bytes: u16 = 0,
    boot_interface: bool = false,
    protocol: u8 = 0,
};

const ra8_usb_desc_msc_t = extern struct {
    in_ep: u8 = 0,
    out_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const ra8_usb_class_payload_t = extern union {
    cdc_acm: ra8_usb_desc_cdc_acm_t,
    hid: ra8_usb_desc_hid_t,
    msc: ra8_usb_desc_msc_t,
    dfu: ra8_usb_desc_dfu_t,
};

const ra8_usb_class_t = extern struct {
    kind: u8 = 0,
    payload: ra8_usb_class_payload_t = .{ .dfu = .{} },
};

const ra8_usb_device_cfg_t = extern struct {
    desc: ?*const ra8_usb_desc_device_t = null,
    classes: ?[*]const ra8_usb_class_t = null,
    class_count: u8 = 0,
};

const ra8_usb_device_frameworks_t = extern struct {
    device: ?[*]u8 = null,
    device_cap: u32 = 0,
    device_len: u32 = 0,
    strings: ?[*]u8 = null,
    strings_cap: u32 = 0,
    strings_len: u32 = 0,
    langid: ?[*]u8 = null,
    langid_cap: u32 = 0,
    langid_len: u32 = 0,
};

comptime {
    if (@sizeOf(ra8_usb_desc_device_t) != 28) @compileError("dev desc size mismatch");
    if (@sizeOf(ra8_usb_desc_dfu_t) != 12) @compileError("dfu desc size mismatch");
    if (@sizeOf(ra8_usb_class_t) != 14) @compileError("usb class size mismatch");
    if (@sizeOf(ra8_usb_device_frameworks_t) != 36) @compileError("usb fw size mismatch");
}

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_on(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) ra8_err_t;
extern fn ra8_cgc_usbhs_pll_enable() callconv(.c) ra8_err_t;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_usb_device_compose(cfg: *const ra8_usb_device_cfg_t, fw: *ra8_usb_device_frameworks_t) callconv(.c) ra8_err_t;
extern fn _ux_system_initialize(non_cached_memory_pool_start: ?*anyopaque, non_cached_memory_size: u32, cached_memory_pool_start: ?*anyopaque, cached_memory_size: u32) callconv(.c) u32;
extern fn _ux_device_stack_initialize(
    device_framework_high_speed: [*]u8,
    device_framework_length_high_speed: u32,
    device_framework_full_speed: [*]u8,
    device_framework_length_full_speed: u32,
    string_framework: [*]u8,
    string_framework_length: u32,
    language_id_framework: [*]u8,
    language_id_framework_length: u32,
    ux_system_slave_change_function: ?*const fn (u32) callconv(.c) u32,
) callconv(.c) u32;

var s_usbx_pool: [32768]u8 = @splat(0);
var s_device_framework: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_langid_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_dbg_flip_state: u32 = k_phase_boot;
var s_dbg_pass_count: u32 = 0;

const k_flip_usb_dev = ra8_usb_desc_device_t{
    .vid = 0x1209,
    .pid = 0x0001,
    .bcd_device = 0x0100,
    .manufacturer = "RA8",
    .product = "USB Role Flip",
    .serial = "1",
};

const k_flip_usb_dfu = ra8_usb_desc_dfu_t{
    .can_download = true,
    .transfer_bytes = 64,
    .detach_timeout_ms = 1000,
    .bcd_dfu = 0x0110,
};

fn flipInitUsbxStack() ra8_err_t {
    const function = ra8_usb_class_t{
        .kind = k_ra8_usb_class_dfu,
        .payload = .{ .dfu = k_flip_usb_dfu },
    };
    const cfg = ra8_usb_device_cfg_t{
        .desc = &k_flip_usb_dev,
        .classes = @ptrCast(&function),
        .class_count = 1,
    };
    var fw = ra8_usb_device_frameworks_t{
        .device = &s_device_framework,
        .device_cap = @intCast(s_device_framework.len),
        .strings = &s_string_framework,
        .strings_cap = @intCast(s_string_framework.len),
        .langid = &s_langid_framework,
        .langid_cap = @intCast(s_langid_framework.len),
    };
    const err = ra8_usb_device_compose(&cfg, &fw);
    if (err != k_ra8_ok) return err;
    if (_ux_system_initialize(&s_usbx_pool, @intCast(s_usbx_pool.len), null, 0) != k_ux_success) {
        return k_ra8_err_invalid_state;
    }
    if (_ux_device_stack_initialize(
        &s_device_framework,
        fw.device_len,
        &s_device_framework,
        fw.device_len,
        &s_string_framework,
        fw.strings_len,
        &s_langid_framework,
        fw.langid_len,
        null,
    ) != k_ux_success) {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn flipLog(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn flipPanicHalt() noreturn {
    flipLog("usb_role_flip: role swap failed!\r\n");
    _ = ra8_board_led_on(k_ra8_board_led1);
    while (true) {
        asm volatile ("wfi");
    }
}

fn flipSetupOrHalt() void {
    const bringup_cfg = ra8_board_bringup_cfg_t{
        .console_baud = k_flip_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) flipPanicHalt();
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) flipPanicHalt();
    if (ra8_cgc_usbhs_pll_enable() != k_ra8_ok) flipPanicHalt();
    if (flipInitUsbxStack() != k_ra8_ok) flipPanicHalt();
}

fn setFlipState(v: u32) void {
    @as(*volatile u32, &s_dbg_flip_state).* = v;
}

fn flipExecuteLadder() ra8_err_t {
    setFlipState(k_phase_cfg_a);
    var err = steps.usb_role_flip_setup_cfg_a();
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_flip_settle_ms);

    setFlipState(k_phase_teardown1);
    err = steps.usb_role_flip_teardown_cfg_a();
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_flip_settle_ms);

    setFlipState(k_phase_cfg_b);
    err = steps.usb_role_flip_setup_cfg_b();
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_flip_settle_ms);

    setFlipState(k_phase_teardown2);
    err = steps.usb_role_flip_teardown_cfg_b();
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_flip_settle_ms);

    setFlipState(k_phase_pass);
    const p = @as(*volatile u32, &s_dbg_pass_count);
    p.* = p.* + 1;
    return k_ra8_ok;
}

pub fn main() void {
    flipSetupOrHalt();
    ra8_isr_globals_enable();
    flipLog("usb_role_flip: starting runtime USB role swap selftest...\r\n");
    if (flipExecuteLadder() != k_ra8_ok) flipPanicHalt();
    _ = ra8_board_led_on(k_ra8_board_led2);
    flipLog("USB SELFTEST ROLE-FLIP PASS\r\n");
    while (true) {
        asm volatile ("wfi");
    }
}
