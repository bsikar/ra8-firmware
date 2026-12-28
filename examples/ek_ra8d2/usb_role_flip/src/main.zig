// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! USB runtime role-flip self-loop application.

const steps = @import("usb_role_flip_steps.zig");
const usb_rt = @import("ra8_usb_core_runtime");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const usb_types = @import("usb_types");
comptime {
    _ = steps;
}

const Ra8Err = u16;
const k_ra8_ok: Ra8Err = 0;
const k_ra8_err_invalid_state: Ra8Err = 260;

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

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8UsbDescDevice = extern struct {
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

const Ra8UsbDescDfu = extern struct {
    can_download: bool = false,
    can_upload: bool = false,
    manifestation_tolerant: bool = false,
    will_detach: bool = false,
    dfu_mode: bool = false,
    detach_timeout_ms: u16 = 0,
    transfer_bytes: u16 = 0,
    bcd_dfu: u16 = 0,
};

const Ra8UsbDescCdcAcm = extern struct {
    notify_ep: u8 = 0,
    notify_bytes: u16 = 0,
    notify_interval_ms: u8 = 0,
    out_ep: u8 = 0,
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const Ra8UsbDescHid = extern struct {
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    poll_interval_ms: u8 = 0,
    report_bytes: u16 = 0,
    boot_interface: bool = false,
    protocol: u8 = 0,
};

const Ra8UsbDescMsc = extern struct {
    in_ep: u8 = 0,
    out_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

const Ra8UsbClassPayload = extern union {
    cdc_acm: Ra8UsbDescCdcAcm,
    hid: Ra8UsbDescHid,
    msc: Ra8UsbDescMsc,
    dfu: Ra8UsbDescDfu,
};

const Ra8UsbClass = extern struct {
    kind: u8 = 0,
    payload: Ra8UsbClassPayload = .{ .dfu = .{} },
};

const Ra8UsbDeviceCfg = extern struct {
    desc: ?*const Ra8UsbDescDevice = null,
    classes: ?[*]const Ra8UsbClass = null,
    class_count: u8 = 0,
};

const Ra8UsbDeviceFrameworks = extern struct {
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
    if (@sizeOf(Ra8UsbDescDevice) != 28) @compileError("dev desc size mismatch");
    if (@sizeOf(Ra8UsbDescDfu) != 12) @compileError("dfu desc size mismatch");
    if (@sizeOf(Ra8UsbClass) != 14) @compileError("usb class size mismatch");
    if (@sizeOf(Ra8UsbDeviceFrameworks) != 36) @compileError("usb fw size mismatch");
}

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
inline fn ra8_board_led_on(led: u8) Ra8Err {
    return board.leds.on(led);
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) Ra8Err {
    return board.console.write(data[0..len]);
}
const ra8_cgc_usbfs_clock_enable = hal.abi.ra8_cgc_usbfs_clock_enable;
const ra8_cgc_usbhs_pll_enable = hal.abi.ra8_cgc_usbhs_pll_enable;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;
const ra8_usb_device_compose = usb_pal.abi.ra8_usb_device_compose;
const _ux_system_initialize = usb_rt.system._ux_system_initialize;
const _ux_device_stack_initialize = usb_rt.device._ux_device_stack_initialize;

var s_usbx_pool: [32768]u8 = @splat(0);
var s_device_framework: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
var s_langid_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
var s_dbg_flip_state: u32 = k_phase_boot;
var s_dbg_pass_count: u32 = 0;

const k_flip_usb_dev = Ra8UsbDescDevice{
    .vid = 0x1209,
    .pid = 0x0001,
    .bcd_device = 0x0100,
    .manufacturer = "RA8",
    .product = "USB Role Flip",
    .serial = "1",
};

const k_flip_usb_dfu = Ra8UsbDescDfu{
    .can_download = true,
    .transfer_bytes = 64,
    .detach_timeout_ms = 1000,
    .bcd_dfu = 0x0110,
};

fn flipInitUsbxStack() Ra8Err {
    const function = Ra8UsbClass{
        .kind = k_ra8_usb_class_dfu,
        .payload = .{ .dfu = k_flip_usb_dfu },
    };
    const cfg = Ra8UsbDeviceCfg{
        .desc = &k_flip_usb_dev,
        .classes = @ptrCast(&function),
        .class_count = 1,
    };
    var fw = Ra8UsbDeviceFrameworks{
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
    const bringup_cfg = Ra8BoardBringupCfg{
        .console_baud = k_flip_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) flipPanicHalt();
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) flipPanicHalt();
    if (ra8_cgc_usbhs_pll_enable() != k_ra8_ok) flipPanicHalt();
    if (flipInitUsbxStack() != k_ra8_ok) flipPanicHalt();
}

fn setFlipState(v: u32) void {
    @as(*volatile u32, &s_dbg_flip_state).* = v;
}

fn flipExecuteLadder() Ra8Err {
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
