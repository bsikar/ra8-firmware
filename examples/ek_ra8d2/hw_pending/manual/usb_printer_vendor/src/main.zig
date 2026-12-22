//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native (bare-metal) USB printer + vendor composite device for EK-RA8D2.

const std = @import("std");

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_supported: u16 = 263;
const k_ra8_err_null_ptr: u16 = 1284;

const k_demo_console_baud: u32 = 115200;
const k_demo_poll_budget: u32 = 200000;
const k_demo_bulk_cap: usize = 64;

const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_dev_state_default: u8 = 1;
const k_ra8_usb_dev_state_configured: u8 = 3;
const k_ra8_board_usb_port_fs: u8 = 0;
const k_ra8_board_usb_role_device: u8 = 0;

const k_demo_int_brdy: u16 = 1 << 8;
const k_demo_int_ctrt: u16 = 1 << 11;
const k_demo_int_dvst: u16 = 1 << 12;

const k_pv_bm_type_mask: u8 = 0x60;
const k_pv_bm_type_standard: u8 = 0x00;
const k_pv_bm_type_class: u8 = 0x20;
const k_pv_bm_type_vendor: u8 = 0x40;

const k_pv_std_set_address: u8 = 0x05;
const k_pv_std_get_descriptor: u8 = 0x06;
const k_pv_std_set_configuration: u8 = 0x09;

const k_pv_dt_device: u8 = 0x01;
const k_pv_dt_config: u8 = 0x02;
const k_pv_dt_string: u8 = 0x03;

const k_pv_pprn_get_device_id: u8 = 0x00;
const k_pv_pprn_get_port_status: u8 = 0x01;

const PvAction = enum(u8) {
    stall = 0,
    get_device_desc = 1,
    get_config_desc = 2,
    get_string_desc = 3,
    set_address = 4,
    set_configuration = 5,
    printer_class = 6,
    vendor_class = 7,
};

const Ra8UsbSetup = extern struct {
    bm_request_type: u8 = 0,
    b_request: u8 = 0,
    w_value: u16 = 0,
    w_index: u16 = 0,
    w_length: u16 = 0,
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

const PprnSetupFn = ?*const fn (?*anyopaque, ?*const Ra8UsbSetup) callconv(.c) u16;
const PvndSetupFn = ?*const fn (?*anyopaque, ?*const Ra8UsbSetup) callconv(.c) u16;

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
inline fn ra8_board_usb_port_init(port: u8, role: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_usb_port_init(port: u8, role: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usb_port_init(port, role));
}
extern fn ra8_cgc_usbfs_clock_enable() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_usb_pprn_init(speed: u8) callconv(.c) u16;
extern fn ra8_usb_pprn_set_descriptors(desc: [*]const u8, desc_len: u16, device_id: [*]const u8, device_id_len: u16) callconv(.c) u16;
extern fn ra8_usb_pprn_attach_setup_handler(setup_fn: PprnSetupFn, ctx: ?*anyopaque) callconv(.c) u16;
extern fn ra8_usb_pprn_handle_setup(setup: *const Ra8UsbSetup) callconv(.c) u16;
extern fn ra8_usb_pprn_get_port_status(out_status: *u8) callconv(.c) u16;
extern fn ra8_usb_pprn_recv(buf: [*]u8, max_len: u16, got_len: *u16) callconv(.c) u16;
extern fn ra8_usb_pvnd_init(speed: u8) callconv(.c) u16;
extern fn ra8_usb_pvnd_set_descriptors(desc: [*]const u8, desc_len: u16) callconv(.c) u16;
extern fn ra8_usb_pvnd_attach_setup_handler(setup_fn: PvndSetupFn, ctx: ?*anyopaque) callconv(.c) u16;
extern fn ra8_usb_pvnd_handle_setup(setup: *const Ra8UsbSetup) callconv(.c) u16;
extern fn ra8_usb_pvnd_recv(buf: [*]u8, max_len: u16, got_len: *u16) callconv(.c) u16;
extern fn ra8_usb_pvnd_send(data: [*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) u16;
extern fn ra8_usb_get_status(speed: u8, out_mask: *u16) callconv(.c) u16;
extern fn ra8_usb_clear_status(speed: u8, mask: u16) callconv(.c) u16;
extern fn ra8_usb_read_setup_if_valid(speed: u8, out_setup: *Ra8UsbSetup) callconv(.c) u16;
extern fn ra8_usb_dcp_in_data(speed: u8, data: [*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_usb_set_address(speed: u8, address: u8) callconv(.c) u16;
extern fn ra8_usb_control_response(speed: u8, accept: bool) callconv(.c) u16;
extern fn ra8_usb_get_device_state(speed: u8, out_state: *u8) callconv(.c) u16;
extern fn ra8_usb_device_busreset_rearm(speed: u8) callconv(.c) u16;

const k_pv_device_desc = [_]u8{
    0x12, 0x01, 0x00, 0x02, 0x00, 0x00, 0x00, 0x40,
    0x09, 0x12, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00,
    0x00, 0x01,
};

const k_pv_config_desc = [_]u8{
    0x09, 0x02, 0x37, 0x00, 0x02, 0x01, 0x00, 0x80, 0x32,
    0x09, 0x04, 0x00, 0x00, 0x02, 0x07, 0x01, 0x02, 0x00,
    0x07, 0x05, 0x01, 0x02, 0x40, 0x00, 0x00, 0x07, 0x05,
    0x82, 0x02, 0x40, 0x00, 0x00, 0x09, 0x04, 0x01, 0x00,
    0x02, 0xFF, 0x00, 0x00, 0x00, 0x07, 0x05, 0x81, 0x02,
    0x40, 0x00, 0x00, 0x07, 0x05, 0x02, 0x02, 0x40, 0x00,
    0x00,
};

const k_pv_string0_desc = [_]u8{ 0x04, 0x03, 0x09, 0x04 };

const s_device_id = [_]u8{
    0x00, 0x31, 'M', 'F', 'G', ':', 'R', 'e', 'n', 'e', 's', 'a', 's', ';',
    'M',  'D',  'L', ':', 'E', 'K', '-', 'R', 'A', '8', 'D', '2', ';', 'C',
    'M',  'D',  ':', 'R', 'A', 'W', ';', 'C', 'L', 'S', ':', 'P', 'R', 'I',
    'N',  'T',  'E', 'R', ';', 'D', 'E', 'S', 'C', ':', 'R', 'A', '8',
};

var s_configured: bool = false;
pub export var g_usb_print_jobs: u32 = 0;
pub export var g_usb_vendor_loops: u32 = 0;

fn pvClampLen(available: u16, requested: u16) u16 {
    return @min(available, requested);
}

fn pvRouteSetup(setup: *const Ra8UsbSetup) PvAction {
    const req_type = setup.bm_request_type & k_pv_bm_type_mask;
    return switch (req_type) {
        k_pv_bm_type_standard => switch (setup.b_request) {
            k_pv_std_get_descriptor => switch (@as(u8, @truncate(setup.w_value >> 8))) {
                k_pv_dt_device => .get_device_desc,
                k_pv_dt_config => .get_config_desc,
                k_pv_dt_string => .get_string_desc,
                else => .stall,
            },
            k_pv_std_set_address => .set_address,
            k_pv_std_set_configuration => .set_configuration,
            else => .stall,
        },
        k_pv_bm_type_class => .printer_class,
        k_pv_bm_type_vendor => .vendor_class,
        else => .stall,
    };
}

fn pvDescriptor(action: PvAction) ?[]const u8 {
    return switch (action) {
        .get_device_desc => &k_pv_device_desc,
        .get_config_desc => &k_pv_config_desc,
        .get_string_desc => &k_pv_string0_desc,
        else => null,
    };
}

fn demoPuts(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn demoPrinterSetup(ctx: ?*anyopaque, setup_opt: ?*const Ra8UsbSetup) callconv(.c) u16 {
    _ = ctx;
    const setup = setup_opt orelse return k_ra8_err_null_ptr;
    if (setup.b_request == k_pv_pprn_get_port_status) {
        var status: u8 = 0;
        const st_err = ra8_usb_pprn_get_port_status(&status);
        if (st_err != k_ra8_ok) return st_err;
        return ra8_usb_dcp_in_data(k_ra8_usb_speed_fs, @ptrCast(&status), 1);
    }
    if (setup.b_request == k_pv_pprn_get_device_id) {
        const want = pvClampLen(@intCast(s_device_id.len), setup.w_length);
        return ra8_usb_dcp_in_data(k_ra8_usb_speed_fs, &s_device_id, want);
    }
    return k_ra8_ok;
}

fn demoVendorSetup(ctx: ?*anyopaque, setup_opt: ?*const Ra8UsbSetup) callconv(.c) u16 {
    _ = ctx;
    if (setup_opt == null) return k_ra8_err_null_ptr;
    return k_ra8_ok;
}

fn demoStageDescriptor(action: PvAction, setup: *const Ra8UsbSetup) u16 {
    const desc = pvDescriptor(action) orelse return k_ra8_err_not_supported;
    const want = pvClampLen(@intCast(desc.len), setup.w_length);
    return ra8_usb_dcp_in_data(k_ra8_usb_speed_fs, desc.ptr, want);
}

fn demoDispatchSetup(setup: *const Ra8UsbSetup) void {
    const action = pvRouteSetup(setup);
    const err: u16 = switch (action) {
        .get_device_desc, .get_config_desc, .get_string_desc => demoStageDescriptor(action, setup),
        .set_address => blk: {
            const e = ra8_usb_set_address(k_ra8_usb_speed_fs, @truncate(setup.w_value));
            break :blk if (e == k_ra8_ok) ra8_usb_control_response(k_ra8_usb_speed_fs, true) else e;
        },
        .set_configuration => ra8_usb_control_response(k_ra8_usb_speed_fs, true),
        .printer_class => ra8_usb_pprn_handle_setup(setup),
        .vendor_class => ra8_usb_pvnd_handle_setup(setup),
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
        _ = ra8_usb_device_busreset_rearm(k_ra8_usb_speed_fs);
    } else if (state == k_ra8_usb_dev_state_configured and !@as(*const volatile bool, &s_configured).*) {
        @as(*volatile bool, &s_configured).* = true;
        demoPuts("USB PRINTER+VENDOR CONFIGURED\r\n");
    }
}

fn demoDrainPrintJob() void {
    var job: [k_demo_bulk_cap]u8 = @splat(0);
    var got: u16 = 0;
    if (ra8_usb_pprn_recv(&job, job.len, &got) == k_ra8_ok and got > 0) {
        _ = ra8_board_uart_console_write(&job, got);
        @as(*volatile u32, &g_usb_print_jobs).* +%= 1;
    }
}

fn demoDrainVendor() void {
    var pkt: [k_demo_bulk_cap]u8 = @splat(0);
    var got: u16 = 0;
    if (ra8_usb_pvnd_recv(&pkt, pkt.len, &got) == k_ra8_ok and got > 0) {
        _ = ra8_usb_pvnd_send(&pkt, got);
        @as(*volatile u32, &g_usb_vendor_loops).* +%= 1;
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
        demoDrainPrintJob();
        demoDrainVendor();
    }
}

fn demoPanicHalt() noreturn {
    demoPuts("usb_printer_vendor: FAIL bring-up\r\n");
    while (true) {
        asm volatile ("wfi");
    }
}

fn demoUsbBringup() u16 {
    const cfg_desc = pvDescriptor(.get_config_desc) orelse return k_ra8_err_not_supported;
    var err = ra8_usb_pprn_init(k_ra8_usb_speed_fs);
    if (err != k_ra8_ok) return err;
    err = ra8_usb_pprn_set_descriptors(cfg_desc.ptr, @intCast(cfg_desc.len), &s_device_id, @intCast(s_device_id.len));
    if (err != k_ra8_ok) return err;
    err = ra8_usb_pvnd_init(k_ra8_usb_speed_fs);
    if (err != k_ra8_ok) return err;
    err = ra8_usb_pvnd_set_descriptors(cfg_desc.ptr, @intCast(cfg_desc.len));
    if (err != k_ra8_ok) return err;
    err = ra8_usb_pprn_attach_setup_handler(demoPrinterSetup, null);
    if (err != k_ra8_ok) return err;
    err = ra8_usb_pvnd_attach_setup_handler(demoVendorSetup, null);
    if (err != k_ra8_ok) return err;
    return ra8_usb_device_attach(k_ra8_usb_speed_fs, true);
}

pub fn main() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = k_demo_console_baud };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) demoPanicHalt();
    if (ra8_cgc_usbfs_clock_enable() != k_ra8_ok) demoPanicHalt();
    if (ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device) != k_ra8_ok) demoPanicHalt();
    ra8_isr_globals_enable();
    if (demoUsbBringup() != k_ra8_ok) demoPanicHalt();
    demoPuts("USB PRINTER+VENDOR READY\r\n");
    for (0..k_demo_poll_budget) |_| {
        demoPollOnce();
    }
    while (true) {
        demoPollOnce();
    }
}
