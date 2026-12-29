//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native (bare-metal) USB printer + vendor composite device for EK-RA8D2.

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const not_supported: u16 = 263;
const null_ptr: u16 = 1284;

const demo_console_baud: u32 = 115200;
const demo_poll_budget: u32 = 200000;
const demo_bulk_cap: usize = 64;

const ra8_usb_speed_fs: u8 = 0;
const ra8_usb_dev_state_default: u8 = 1;
const ra8_usb_dev_state_configured: u8 = 3;
const ra8_board_usb_port_fs: u8 = 0;
const ra8_board_usb_role_device: u8 = 0;

const demo_int_brdy: u16 = 1 << 8;
const demo_int_ctrt: u16 = 1 << 11;
const demo_int_dvst: u16 = 1 << 12;

const pv_bm_type_mask: u8 = 0x60;
const pv_bm_type_standard: u8 = 0x00;
const pv_bm_type_class: u8 = 0x20;
const pv_bm_type_vendor: u8 = 0x40;

const pv_std_set_address: u8 = 0x05;
const pv_std_get_descriptor: u8 = 0x06;
const pv_std_set_configuration: u8 = 0x09;

const pv_dt_device: u8 = 0x01;
const pv_dt_config: u8 = 0x02;
const pv_dt_string: u8 = 0x03;

const pv_pprn_get_device_id: u8 = 0x00;
const pv_pprn_get_port_status: u8 = 0x01;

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
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    return board.console.write(data[0..len]);
}
inline fn ra8_board_usb_port_init(port: u8, role: u8) u16 {
    return board.usb.portInit(port, role);
}
const ra8_cgc_usbfs_clock_enable = hal.abi.ra8_cgc_usbfs_clock_enable;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
fn ra8_usb_pprn_init(speed: u8) u16 {
    return hal.abi.ra8_usb_pprn_init(speed);
}
fn ra8_usb_pprn_set_descriptors(desc: [*]const u8, desc_len: u16, device_id: [*]const u8, device_id_len: u16) u16 {
    return hal.abi.ra8_usb_pprn_set_descriptors(@ptrCast(desc), desc_len, @ptrCast(device_id), device_id_len);
}
fn ra8_usb_pprn_attach_setup_handler(setup_fn: PprnSetupFn, ctx: ?*anyopaque) u16 {
    return hal.abi.ra8_usb_pprn_attach_setup_handler(@ptrCast(setup_fn), ctx);
}
fn ra8_usb_pprn_handle_setup(setup: *const Ra8UsbSetup) u16 {
    return hal.abi.ra8_usb_pprn_handle_setup(setup);
}
fn ra8_usb_pprn_get_port_status(out_status: *u8) u16 {
    return hal.abi.ra8_usb_pprn_get_port_status(out_status);
}
fn ra8_usb_pprn_recv(buf: [*]u8, max_len: u16, got_len: *u16) u16 {
    return hal.abi.ra8_usb_pprn_recv(@ptrCast(buf), max_len, got_len);
}
fn ra8_usb_pvnd_init(speed: u8) u16 {
    return hal.abi.ra8_usb_pvnd_init(speed);
}
fn ra8_usb_pvnd_set_descriptors(desc: [*]const u8, desc_len: u16) u16 {
    return hal.abi.ra8_usb_pvnd_set_descriptors(@ptrCast(desc), desc_len);
}
fn ra8_usb_pvnd_attach_setup_handler(setup_fn: PvndSetupFn, ctx: ?*anyopaque) u16 {
    return hal.abi.ra8_usb_pvnd_attach_setup_handler(@ptrCast(setup_fn), ctx);
}
fn ra8_usb_pvnd_handle_setup(setup: *const Ra8UsbSetup) u16 {
    return hal.abi.ra8_usb_pvnd_handle_setup(setup);
}
fn ra8_usb_pvnd_recv(buf: [*]u8, max_len: u16, got_len: *u16) u16 {
    return hal.abi.ra8_usb_pvnd_recv(@ptrCast(buf), max_len, got_len);
}
fn ra8_usb_pvnd_send(data: [*]const u8, len: u16) u16 {
    return hal.abi.ra8_usb_pvnd_send(@ptrCast(data), len);
}
const ra8_usb_device_attach = hal.abi.ra8_usb_device_attach;
const ra8_usb_get_status = hal.usb.device.getStatus;
const ra8_usb_clear_status = hal.abi.ra8_usb_clear_status;
fn ra8_usb_read_setup_if_valid(speed: u8, out_setup: *Ra8UsbSetup) u16 {
    return hal.abi.ra8_usb_read_setup_if_valid(speed, out_setup);
}
const ra8_usb_dcp_in_data = hal.abi.ra8_usb_dcp_in_data;
fn ra8_usb_set_address(speed: u8, address: u8) u16 {
    return hal.abi.ra8_usb_set_address(speed, address);
}
const ra8_usb_control_response = hal.abi.ra8_usb_control_response;
fn ra8_usb_get_device_state(speed: u8, out_state: *u8) u16 {
    return hal.abi.ra8_usb_get_device_state(speed, out_state);
}
const ra8_usb_device_busreset_rearm = hal.abi.ra8_usb_device_busreset_rearm;

const pv_device_desc = [_]u8{
    0x12, 0x01, 0x00, 0x02, 0x00, 0x00, 0x00, 0x40,
    0x09, 0x12, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00,
    0x00, 0x01,
};

const pv_config_desc = [_]u8{
    0x09, 0x02, 0x37, 0x00, 0x02, 0x01, 0x00, 0x80, 0x32,
    0x09, 0x04, 0x00, 0x00, 0x02, 0x07, 0x01, 0x02, 0x00,
    0x07, 0x05, 0x01, 0x02, 0x40, 0x00, 0x00, 0x07, 0x05,
    0x82, 0x02, 0x40, 0x00, 0x00, 0x09, 0x04, 0x01, 0x00,
    0x02, 0xFF, 0x00, 0x00, 0x00, 0x07, 0x05, 0x81, 0x02,
    0x40, 0x00, 0x00, 0x07, 0x05, 0x02, 0x02, 0x40, 0x00,
    0x00,
};

const pv_string0_desc = [_]u8{ 0x04, 0x03, 0x09, 0x04 };

const device_id_state = [_]u8{
    0x00, 0x31, 'M', 'F', 'G', ':', 'R', 'e', 'n', 'e', 's', 'a', 's', ';',
    'M',  'D',  'L', ':', 'E', 'K', '-', 'R', 'A', '8', 'D', '2', ';', 'C',
    'M',  'D',  ':', 'R', 'A', 'W', ';', 'C', 'L', 'S', ':', 'P', 'R', 'I',
    'N',  'T',  'E', 'R', ';', 'D', 'E', 'S', 'C', ':', 'R', 'A', '8',
};

var configured: bool = false;
pub export var g_usb_print_jobs: u32 = 0;
pub export var g_usb_vendor_loops: u32 = 0;

fn pvClampLen(available: u16, requested: u16) u16 {
    return @min(available, requested);
}

fn pvRouteSetup(setup: *const Ra8UsbSetup) PvAction {
    const req_type = setup.bm_request_type & pv_bm_type_mask;
    return switch (req_type) {
        pv_bm_type_standard => switch (setup.b_request) {
            pv_std_get_descriptor => switch (@as(u8, @truncate(setup.w_value >> 8))) {
                pv_dt_device => .get_device_desc,
                pv_dt_config => .get_config_desc,
                pv_dt_string => .get_string_desc,
                else => .stall,
            },
            pv_std_set_address => .set_address,
            pv_std_set_configuration => .set_configuration,
            else => .stall,
        },
        pv_bm_type_class => .printer_class,
        pv_bm_type_vendor => .vendor_class,
        else => .stall,
    };
}

fn pvDescriptor(action: PvAction) ?[]const u8 {
    return switch (action) {
        .get_device_desc => &pv_device_desc,
        .get_config_desc => &pv_config_desc,
        .get_string_desc => &pv_string0_desc,
        else => null,
    };
}

fn demoPuts(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn demoPrinterSetup(ctx: ?*anyopaque, setup_opt: ?*const Ra8UsbSetup) callconv(.c) u16 {
    _ = ctx;
    const setup = setup_opt orelse return null_ptr;
    if (setup.b_request == pv_pprn_get_port_status) {
        var status: u8 = 0;
        const st_err = ra8_usb_pprn_get_port_status(&status);
        if (st_err != ok) return st_err;
        return ra8_usb_dcp_in_data(ra8_usb_speed_fs, @ptrCast(&status), 1);
    }
    if (setup.b_request == pv_pprn_get_device_id) {
        const want = pvClampLen(@intCast(device_id_state.len), setup.w_length);
        return ra8_usb_dcp_in_data(ra8_usb_speed_fs, &device_id_state, want);
    }
    return ok;
}

fn demoVendorSetup(ctx: ?*anyopaque, setup_opt: ?*const Ra8UsbSetup) callconv(.c) u16 {
    _ = ctx;
    if (setup_opt == null) return null_ptr;
    return ok;
}

fn demoStageDescriptor(action: PvAction, setup: *const Ra8UsbSetup) u16 {
    const desc = pvDescriptor(action) orelse return not_supported;
    const want = pvClampLen(@intCast(desc.len), setup.w_length);
    return ra8_usb_dcp_in_data(ra8_usb_speed_fs, desc.ptr, want);
}

fn demoDispatchSetup(setup: *const Ra8UsbSetup) void {
    const action = pvRouteSetup(setup);
    const err: u16 = switch (action) {
        .get_device_desc, .get_config_desc, .get_string_desc => demoStageDescriptor(action, setup),
        .set_address => blk: {
            const e = ra8_usb_set_address(ra8_usb_speed_fs, @truncate(setup.w_value));
            break :blk if (e == ok) ra8_usb_control_response(ra8_usb_speed_fs, true) else e;
        },
        .set_configuration => ra8_usb_control_response(ra8_usb_speed_fs, true),
        .printer_class => ra8_usb_pprn_handle_setup(setup),
        .vendor_class => ra8_usb_pvnd_handle_setup(setup),
        .stall => not_supported,
    };
    if (err != ok) {
        _ = ra8_usb_control_response(ra8_usb_speed_fs, false);
    }
}

fn demoHandleDvst() void {
    var state: u8 = 0;
    if (ra8_usb_get_device_state(ra8_usb_speed_fs, &state) != ok) return;
    if (state == ra8_usb_dev_state_default) {
        _ = ra8_usb_device_busreset_rearm(ra8_usb_speed_fs);
    } else if (state == ra8_usb_dev_state_configured and !@as(*const volatile bool, &configured).*) {
        @as(*volatile bool, &configured).* = true;
        demoPuts("USB PRINTER+VENDOR CONFIGURED\r\n");
    }
}

fn demoDrainPrintJob() void {
    var job: [demo_bulk_cap]u8 = @splat(0);
    var got: u16 = 0;
    if (ra8_usb_pprn_recv(&job, job.len, &got) == ok and got > 0) {
        _ = ra8_board_uart_console_write(&job, got);
        @as(*volatile u32, &g_usb_print_jobs).* +%= 1;
    }
}

fn demoDrainVendor() void {
    var pkt: [demo_bulk_cap]u8 = @splat(0);
    var got: u16 = 0;
    if (ra8_usb_pvnd_recv(&pkt, pkt.len, &got) == ok and got > 0) {
        _ = ra8_usb_pvnd_send(&pkt, got);
        @as(*volatile u32, &g_usb_vendor_loops).* +%= 1;
    }
}

fn demoPollOnce() void {
    var sts: u16 = 0;
    if (ra8_usb_get_status(ra8_usb_speed_fs, &sts) != ok) return;
    if ((sts & demo_int_ctrt) != 0) {
        _ = ra8_usb_clear_status(ra8_usb_speed_fs, demo_int_ctrt);
        var setup = Ra8UsbSetup{};
        if (ra8_usb_read_setup_if_valid(ra8_usb_speed_fs, &setup) == ok) {
            demoDispatchSetup(&setup);
        } else {
            _ = ra8_usb_control_response(ra8_usb_speed_fs, true);
        }
    }
    if ((sts & demo_int_dvst) != 0) {
        _ = ra8_usb_clear_status(ra8_usb_speed_fs, demo_int_dvst);
        demoHandleDvst();
    }
    if ((sts & demo_int_brdy) != 0) {
        _ = ra8_usb_clear_status(ra8_usb_speed_fs, demo_int_brdy);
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
    const cfg_desc = pvDescriptor(.get_config_desc) orelse return not_supported;
    var err = ra8_usb_pprn_init(ra8_usb_speed_fs);
    if (err != ok) return err;
    err = ra8_usb_pprn_set_descriptors(cfg_desc.ptr, @intCast(cfg_desc.len), &device_id_state, @intCast(device_id_state.len));
    if (err != ok) return err;
    err = ra8_usb_pvnd_init(ra8_usb_speed_fs);
    if (err != ok) return err;
    err = ra8_usb_pvnd_set_descriptors(cfg_desc.ptr, @intCast(cfg_desc.len));
    if (err != ok) return err;
    err = ra8_usb_pprn_attach_setup_handler(demoPrinterSetup, null);
    if (err != ok) return err;
    err = ra8_usb_pvnd_attach_setup_handler(demoVendorSetup, null);
    if (err != ok) return err;
    return ra8_usb_device_attach(ra8_usb_speed_fs, true);
}

pub fn main() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .console_baud = demo_console_baud };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != ok) demoPanicHalt();
    if (ra8_cgc_usbfs_clock_enable() != ok) demoPanicHalt();
    if (ra8_board_usb_port_init(ra8_board_usb_port_fs, ra8_board_usb_role_device) != ok) demoPanicHalt();
    ra8_isr_globals_enable();
    if (demoUsbBringup() != ok) demoPanicHalt();
    demoPuts("USB PRINTER+VENDOR READY\r\n");
    for (0..demo_poll_budget) |_| {
        demoPollOnce();
    }
    while (true) {
        demoPollOnce();
    }
}
