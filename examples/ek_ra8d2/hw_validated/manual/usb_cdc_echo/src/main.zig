//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native (bare-metal) USB CDC-ACM echo device on EK-RA8D2.

const std = @import("std");

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_supported: u16 = 263;
const k_ra8_err_null_ptr: u16 = 1284;

const k_demo_echo_buf_bytes: usize = 64;
const k_demo_poll_budget: u32 = 200000;

const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_dev_state_default: u8 = 1;
const k_ra8_usb_dev_state_configured: u8 = 3;
const k_ra8_cdc_pipe_bulk_out: u8 = 2;
const k_ra8_cdc_req_get_line_coding: u8 = 33;

const k_ra8_board_usb_port_fs: u8 = 0;
const k_ra8_board_usb_role_device: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_led1: u8 = 0;

const k_demo_int_brdy: u16 = 1 << 8;
const k_demo_int_ctrt: u16 = 1 << 11;
const k_demo_int_dvst: u16 = 1 << 12;

const k_cdc_ch9_bm_type_mask: u8 = 0x60;
const k_cdc_ch9_bm_type_standard: u8 = 0x00;
const k_cdc_ch9_bm_type_class: u8 = 0x20;
const k_cdc_ch9_std_set_address: u8 = 0x05;
const k_cdc_ch9_std_get_descriptor: u8 = 0x06;
const k_cdc_ch9_std_set_configuration: u8 = 0x09;
const k_cdc_ch9_dt_device: u8 = 0x01;
const k_cdc_ch9_dt_config: u8 = 0x02;
const k_cdc_ch9_dt_string: u8 = 0x03;

const CdcCh9Action = enum(u8) {
    stall = 0,
    get_device_desc = 1,
    get_config_desc = 2,
    get_string_langid = 3,
    get_string_mfg = 4,
    get_string_prod = 5,
    get_string_serial = 6,
    set_address = 7,
    set_configuration = 8,
    cdc_class = 9,
};

const Ra8UsbSetup = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
};

const Ra8UsbCdcLineCoding = extern struct {
    dte_rate: u32 = 0,
    char_format: u8 = 0,
    parity_type: u8 = 0,
    data_bits: u8 = 0,
};

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
inline fn ra8_board_usb_port_init(port: u8, role: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_usb_port_init(port: u8, role: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usb_port_init(port, role));
}
extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
extern fn ra8_usb_cdc_init(speed: u8) callconv(.c) u16;
extern fn ra8_usb_cdc_attach(attached: bool) callconv(.c) u16;
extern fn ra8_usb_cdc_send(data: [*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_usb_cdc_recv(out_buf: [*]u8, inout_len: *u16) callconv(.c) u16;
extern fn ra8_usb_cdc_handle_setup(setup: *const Ra8UsbSetup) callconv(.c) u16;
extern fn ra8_usb_cdc_get_line_coding(out: *Ra8UsbCdcLineCoding) callconv(.c) u16;
extern fn ra8_usb_dcp_in_data(speed: u8, data: [*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_usb_set_address(speed: u8, address: u8) callconv(.c) u16;
extern fn ra8_usb_control_response(speed: u8, accept: bool) callconv(.c) u16;
extern fn ra8_usb_rearm_out_pipe(speed: u8, pipe_num: u8) callconv(.c) u16;
extern fn ra8_usb_get_status(speed: u8, out_mask: *u16) callconv(.c) u16;
extern fn ra8_usb_clear_status(speed: u8, mask: u16) callconv(.c) u16;
extern fn ra8_usb_read_setup_if_valid(speed: u8, out_setup: *Ra8UsbSetup) callconv(.c) u16;
extern fn ra8_usb_get_device_state(speed: u8, out_state: *u8) callconv(.c) u16;
extern fn ra8_usb_device_busreset_rearm(speed: u8) callconv(.c) u16;

const k_cdc_device_desc = [_]u8{
    0x12, 0x01, 0x00, 0x02, 0xEF, 0x02, 0x01, 0x40,
    0x09, 0x12, 0x0A, 0x00, 0x00, 0x01, 0x01, 0x02,
    0x03, 0x01,
};

const k_cdc_config_desc = [_]u8{
    0x09, 0x02, 0x4B, 0x00, 0x02, 0x01, 0x00, 0x80, 0x32,
    0x08, 0x0B, 0x00, 0x02, 0x02, 0x02, 0x01, 0x00, 0x09,
    0x04, 0x00, 0x00, 0x01, 0x02, 0x02, 0x01, 0x00, 0x05,
    0x24, 0x00, 0x20, 0x01, 0x05, 0x24, 0x01, 0x01, 0x01,
    0x04, 0x24, 0x02, 0x02, 0x05, 0x24, 0x06, 0x00, 0x01,
    0x07, 0x05, 0x83, 0x03, 0x08, 0x00, 0xFF, 0x09, 0x04,
    0x01, 0x00, 0x02, 0x0A, 0x00, 0x00, 0x00, 0x07, 0x05,
    0x02, 0x02, 0x40, 0x00, 0x00, 0x07, 0x05, 0x81, 0x02,
    0x40, 0x00, 0x00,
};

const k_cdc_string0_desc = [_]u8{ 0x04, 0x03, 0x09, 0x04 };
const k_cdc_string1_desc = [_]u8{
    0x26, 0x03, 'B', 0x00, 'r', 0x00, 'i', 0x00, 'g', 0x00, 'h', 0x00, 't', 0x00, 'o', 0x00, 'n', 0x00,
    ' ',  0x00, 'S', 0x00, 'i', 0x00, 'k', 0x00, 'a', 0x00, 'r', 0x00, 's', 0x00, 'k', 0x00, 'i', 0x00,
    'e',  0x00,
};
const k_cdc_string2_desc = [_]u8{
    0x26, 0x03, 'E', 0x00, 'K', 0x00, '-', 0x00, 'R', 0x00, 'A', 0x00, '8', 0x00, 'D', 0x00, '2', 0x00,
    ' ',  0x00, 'C', 0x00, 'D', 0x00, 'C', 0x00, ' ', 0x00, 'E', 0x00, 'c', 0x00, 'h', 0x00, 'o', 0x00,
    '!',  0x00,
};
const k_cdc_string3_desc = [_]u8{
    0x12, 0x03, '0', 0x00, '0', 0x00, '0', 0x00, '0', 0x00, '0', 0x00, '0', 0x00, '0', 0x00, '1', 0x00,
};

var s_configured: bool = false;
pub export var g_cdc_echo_packets: u32 = 0;
pub export var g_cdc_echo_bytes: u32 = 0;

fn cdcCh9RouteSetup(setup: *const Ra8UsbSetup) CdcCh9Action {
    const req_type = setup.bm_request_type & k_cdc_ch9_bm_type_mask;
    return switch (req_type) {
        k_cdc_ch9_bm_type_standard => switch (setup.b_request) {
            k_cdc_ch9_std_get_descriptor => switch (@as(u8, @truncate(setup.w_value >> 8))) {
                k_cdc_ch9_dt_device => .get_device_desc,
                k_cdc_ch9_dt_config => .get_config_desc,
                k_cdc_ch9_dt_string => switch (@as(u8, @truncate(setup.w_value & 0xFF))) {
                    0 => .get_string_langid,
                    1 => .get_string_mfg,
                    2 => .get_string_prod,
                    3 => .get_string_serial,
                    else => .stall,
                },
                else => .stall,
            },
            k_cdc_ch9_std_set_address => .set_address,
            k_cdc_ch9_std_set_configuration => .set_configuration,
            else => .stall,
        },
        k_cdc_ch9_bm_type_class => .cdc_class,
        else => .stall,
    };
}

fn cdcCh9Descriptor(action: CdcCh9Action) ?[]const u8 {
    return switch (action) {
        .get_device_desc => &k_cdc_device_desc,
        .get_config_desc => &k_cdc_config_desc,
        .get_string_langid => &k_cdc_string0_desc,
        .get_string_mfg => &k_cdc_string1_desc,
        .get_string_prod => &k_cdc_string2_desc,
        .get_string_serial => &k_cdc_string3_desc,
        else => null,
    };
}

fn demoStageDescriptor(action: CdcCh9Action, setup: *const Ra8UsbSetup) u16 {
    const desc = cdcCh9Descriptor(action) orelse return k_ra8_err_not_supported;
    const want: u16 = @min(@as(u16, @intCast(desc.len)), setup.w_length);
    return ra8_usb_dcp_in_data(k_ra8_usb_speed_fs, desc.ptr, want);
}

fn demoHandleCdcClassSetup(setup: *const Ra8UsbSetup) u16 {
    if (setup.b_request == k_ra8_cdc_req_get_line_coding) {
        var coding = Ra8UsbCdcLineCoding{};
        const lc_err = ra8_usb_cdc_get_line_coding(&coding);
        if (lc_err != k_ra8_ok) return lc_err;
        var wire: [7]u8 = @splat(0);
        std.mem.writeInt(u32, wire[0..4], coding.dte_rate, .little);
        wire[4] = coding.char_format;
        wire[5] = coding.parity_type;
        wire[6] = coding.data_bits;
        const want: u16 = @min(7, setup.w_length);
        const in_err = ra8_usb_dcp_in_data(k_ra8_usb_speed_fs, &wire, want);
        if (in_err != k_ra8_ok) return in_err;
    }
    return ra8_usb_cdc_handle_setup(setup);
}

fn demoDispatchSetup(setup: *const Ra8UsbSetup) void {
    const action = cdcCh9RouteSetup(setup);
    const err: u16 = switch (action) {
        .get_device_desc, .get_config_desc, .get_string_langid, .get_string_mfg, .get_string_prod, .get_string_serial => demoStageDescriptor(action, setup),
        .set_address => blk: {
            const e = ra8_usb_set_address(k_ra8_usb_speed_fs, @truncate(setup.w_value));
            break :blk if (e == k_ra8_ok) ra8_usb_control_response(k_ra8_usb_speed_fs, true) else e;
        },
        .set_configuration => blk: {
            const e = ra8_usb_control_response(k_ra8_usb_speed_fs, true);
            if (e == k_ra8_ok) _ = ra8_usb_rearm_out_pipe(k_ra8_usb_speed_fs, k_ra8_cdc_pipe_bulk_out);
            break :blk e;
        },
        .cdc_class => demoHandleCdcClassSetup(setup),
        .stall => k_ra8_err_not_supported,
    };
    if (err != k_ra8_ok) {
        _ = ra8_usb_control_response(k_ra8_usb_speed_fs, false);
    }
}

fn demoHandleDvst() void {
    var state: u8 = 0;
    if (ra8_usb_get_device_state(k_ra8_usb_speed_fs, &state) != k_ra8_ok) return;
    if (state == k_ra8_usb_dev_state_default) {
        @as(*volatile bool, &s_configured).* = false;
        _ = ra8_usb_device_busreset_rearm(k_ra8_usb_speed_fs);
    } else if (state == k_ra8_usb_dev_state_configured and !@as(*const volatile bool, &s_configured).*) {
        @as(*volatile bool, &s_configured).* = true;
        _ = ra8_usb_rearm_out_pipe(k_ra8_usb_speed_fs, k_ra8_cdc_pipe_bulk_out);
        ra8_log_emit_info("USBCDC", "usb_cdc_echo configured");
    }
}

fn demoEchoBulk() void {
    var buf: [k_demo_echo_buf_bytes]u8 = @splat(0);
    var len: u16 = buf.len;
    if (ra8_usb_cdc_recv(&buf, &len) != k_ra8_ok or len == 0) return;
    if (ra8_usb_cdc_send(&buf, len) != k_ra8_ok) return;
    @as(*volatile u32, &g_cdc_echo_packets).* +%= 1;
    @as(*volatile u32, &g_cdc_echo_bytes).* +%= len;
    for (0..len) |_| {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
    }
}

fn demoPollOnce() void {
    var sts: u16 = 0;
    if (ra8_usb_get_status(k_ra8_usb_speed_fs, &sts) != k_ra8_ok) return;
    if ((sts & k_demo_int_ctrt) != 0) {
        _ = ra8_usb_clear_status(k_ra8_usb_speed_fs, k_demo_int_ctrt);
        var setup = Ra8UsbSetup{};
        if (ra8_usb_read_setup_if_valid(k_ra8_usb_speed_fs, &setup) == k_ra8_ok) {
            demoDispatchSetup(&setup);
        } else {
            _ = ra8_usb_control_response(k_ra8_usb_speed_fs, true);
        }
    }
    if ((sts & k_demo_int_dvst) != 0) {
        _ = ra8_usb_clear_status(k_ra8_usb_speed_fs, k_demo_int_dvst);
        demoHandleDvst();
    }
    if ((sts & k_demo_int_brdy) != 0) {
        _ = ra8_usb_clear_status(k_ra8_usb_speed_fs, k_demo_int_brdy);
        demoEchoBulk();
    }
}

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) demoPanicHalt();
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) demoPanicHalt();
    if (ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) demoPanicHalt();
    ra8_log_init();
    ra8_log_emit_info("USBCDC", "usb_cdc_echo boot, CGC PLL2 enable OK");
    ra8_isr_globals_enable();
    if (ra8_usb_cdc_init(k_ra8_usb_speed_fs) != k_ra8_ok) demoPanicHalt();
    if (ra8_usb_cdc_attach(true) != k_ra8_ok) demoPanicHalt();
    for (0..k_demo_poll_budget) |_| {
        demoPollOnce();
    }
    while (true) {
        demoPollOnce();
    }
}
