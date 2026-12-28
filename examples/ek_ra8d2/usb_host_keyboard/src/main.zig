//! USB host-mode HID boot-keyboard over the self-loop.

const std = @import("std");
const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const con = @import("usb_host_keyboard_console.zig");
const dev = @import("usb_host_keyboard_device.zig");

var tx_kernel_up: bool = false;
var typed: [app_cfg.k_hid_nkeys + 1]u8 = @splat(0);
var host_thread: [abi.k_tx_thread_bytes]u8 align(4) = undefined;
var host_stack: [abi.k_hid_host_stack]u8 align(8) = undefined;
var active_sem: [abi.k_tx_sem_bytes]u8 align(4) = undefined;
var sem_name: [11]u8 = "hid_active\x00".*;
var host_name: [9]u8 = "hid_host\x00".*;

var dbg_phase: u32 = 0;
var dbg_rounds_ok: u32 = 0;
var dbg_pid: u32 = 0;
var dbg_mismatch: u32 = abi.k_hid_no_mismatch;
var dbg_pass_count: u32 = 0;
var dbg_last_seq: u32 = 0;
var expect: [abi.k_hid_read_buf]u8 = @splat(0);
var rx_state: [abi.k_hid_read_buf]u8 = @splat(0);

pub export fn SysTick_Handler() callconv(.c) void {
    abi.ra8_time_on_tick();
    const p: *const volatile bool = &tx_kernel_up;
    if (p.*) {
        abi._tx_timer_interrupt();
        abi.ux_dcd_ra8_usb_irq_reenable();
    }
}

fn keycodeToAscii(kc: u8) u8 {
    if (kc >= 0x04 and kc <= 0x1D) return 'A' + (kc - 0x04);
    if (kc >= 0x1E and kc < 0x27) return '1' + (kc - 0x1E);
    if (kc == 0x27) return '0';
    return '?';
}

fn ctrlGetDevDesc(desc: *[18]u8) u32 {
    const setup: abi.UsbSetup = .{
        .bm_request_type = 0x80,
        .b_request = 0x06,
        .w_value = 0x0100,
        .w_index = 0,
        .w_length = 18,
    };
    var rx: u16 = 0;
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, desc, 18, &rx);
    if (err != abi.k_ra8_ok) return err;
    if (rx != 18) return abi.k_ra8_err_hw_error;
    return abi.k_ra8_ok;
}

fn enumHunt(desc: *[18]u8) u32 {
    abi.ra8_delay_ms(200);
    const t0 = abi.ra8_time_ms();
    var spin: u32 = 0;
    while (spin < 50_000_000) : (spin += 1) {
        if (abi.ra8_usb_host_line_state(abi.k_ra8_usb_speed_hs) != 0) break;
        if (abi.ra8_time_ms() - t0 > 2000) break;
    }
    abi.ra8_delay_ms(500);
    var err: u32 = abi.k_ra8_err_hw_timeout;
    for (0..8) |_| {
        _ = abi.ra8_usb_host_bus_reset(abi.k_ra8_usb_speed_hs, true);
        abi.ra8_delay_ms(50);
        _ = abi.ra8_usb_host_bus_reset(abi.k_ra8_usb_speed_hs, false);
        _ = abi.ra8_usb_host_set_uact(abi.k_ra8_usb_speed_hs, true);
        abi.ra8_delay_ms(20);
        _ = abi.ra8_usb_host_set_target(abi.k_ra8_usb_speed_hs, 0);
        err = ctrlGetDevDesc(desc);
        if (err == abi.k_ra8_ok) return abi.k_ra8_ok;
    }
    return err;
}

fn enumSetAddress() u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = 0x00, .b_request = 0x05, .w_value = abi.k_hid_dev_addr };
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, null, 0, null);
    if (err != abi.k_ra8_ok) return err;
    abi.ra8_delay_ms(5);
    return abi.ra8_usb_host_set_target(abi.k_ra8_usb_speed_hs, abi.k_hid_dev_addr);
}

fn enumSetConfig() u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = 0x00, .b_request = 0x09, .w_value = 1 };
    return abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, null, 0, null);
}

fn enumerate(out_pid: *u32) u32 {
    var desc: [18]u8 = @splat(0);
    var err = enumHunt(&desc);
    if (err != abi.k_ra8_ok) {
        _ = con.printFail("enumerate", err);
        return err;
    }
    out_pid.* = @as(u32, desc[10]) | (@as(u32, desc[11]) << 8);
    err = enumSetAddress();
    if (err != abi.k_ra8_ok) {
        _ = con.printFail("set_address", err);
        return err;
    }
    err = enumSetConfig();
    if (err != abi.k_ra8_ok) {
        _ = con.printFail("set_config", err);
        return err;
    }
    err = abi.ra8_usb_host_pipe_setup(abi.k_ra8_usb_speed_hs, abi.k_hid_pipe_in, abi.k_hid_dev_addr, abi.k_hid_ep_in_num, true, abi.k_hid_mps);
    if (err != abi.k_ra8_ok) {
        _ = con.printFail("open_pipes", err);
    }
    return err;
}

fn readRound(round: u32) u32 {
    dev.fillReportBody(expect[0..abi.k_hid_report_len]);
    var rx: u16 = 0;
    const err = abi.ra8_usb_host_bulk_in(abi.k_ra8_usb_speed_hs, abi.k_hid_pipe_in, &rx_state, abi.k_hid_read_buf, &rx);
    if (err != abi.k_ra8_ok) {
        _ = con.printFail("report read", err);
        return err;
    }
    const mm_ptr: *volatile u32 = &dbg_mismatch;
    if (rx != abi.k_hid_report_len) {
        mm_ptr.* = round;
        _ = con.printFail("report length", abi.k_ra8_err_invalid_size);
        return abi.k_ra8_err_invalid_size;
    }
    if (!std.mem.eql(u8, rx_state[1..abi.k_hid_report_len], expect[1..abi.k_hid_report_len])) {
        mm_ptr.* = round;
        _ = con.printFail("report pattern mismatch", abi.k_ra8_err_invalid_state);
        return abi.k_ra8_err_invalid_state;
    }
    const seq_ptr: *volatile u32 = &dbg_last_seq;
    seq_ptr.* = rx_state[0];
    for (0..app_cfg.k_hid_nkeys) |i| typed[i] = keycodeToAscii(rx_state[app_cfg.k_hid_key0_idx + i]);
    typed[app_cfg.k_hid_nkeys] = 0;
    return abi.k_ra8_ok;
}

fn hostPass() u32 {
    const phase_ptr: *volatile u32 = &dbg_phase;
    phase_ptr.* = 1;
    var err = con.print("ra8d2 hid: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_host_init(abi.k_ra8_usb_speed_hs);
    if (err != abi.k_ra8_ok) {
        _ = con.printFail("host init", err);
        return err;
    }
    phase_ptr.* = 2;
    var pid: u32 = 0;
    err = enumerate(&pid);
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
        return err;
    }
    const pid_ptr: *volatile u32 = &dbg_pid;
    pid_ptr.* = pid;
    _ = con.print("ra8d2 hid: enumerated pid=0x");
    _ = con.printHex(pid, 4);
    err = con.print("\r\n");
    if (err != abi.k_ra8_ok) return err;

    phase_ptr.* = 3;
    const ok_ptr: *volatile u32 = &dbg_rounds_ok;
    ok_ptr.* = 0;
    for (0..abi.k_hid_rounds) |r| {
        err = readRound(@intCast(r));
        if (err != abi.k_ra8_ok) {
            _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
            return err;
        }
        ok_ptr.* += 1;
    }
    phase_ptr.* = 4;
    const pass_ptr: *volatile u32 = &dbg_pass_count;
    pass_ptr.* += 1;
    _ = con.print("ra8d2 hid: host decoded keys \"");
    _ = con.print(std.mem.sliceTo(&typed, 0));
    _ = con.print("\" over ");
    _ = con.printDec(abi.k_hid_rounds);
    err = con.print(" reports -- USB HOST KEYBOARD PASS\r\n");
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}

fn hostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(abi.k_hid_boot_wait_ticks);
    while (true) {
        if (hostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(abi.k_hid_retry_ticks);
    }
    while (true) {
        _ = abi._tx_thread_sleep(abi.k_hid_idle_ticks);
    }
}

pub export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    const up_ptr: *volatile bool = &tx_kernel_up;
    up_ptr.* = true;
    _ = abi._txe_semaphore_create(&active_sem, @ptrCast(&sem_name), 0, abi.k_tx_sem_bytes);
    dev.g_active_sem_ptr = &active_sem;
    dev.createDeviceThread();
    _ = abi._txe_thread_create(
        &host_thread,
        @ptrCast(&host_name),
        hostWorker,
        0,
        &host_stack,
        abi.k_hid_host_stack,
        abi.k_hid_host_priority,
        abi.k_hid_host_priority,
        abi.k_tx_no_time_slice,
        abi.k_tx_auto_start,
        abi.k_tx_thread_bytes,
    );
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{
        .console_baud = abi.k_hid_baud,
        .leds_mask = abi.k_ra8_board_bringup_led1 | abi.k_ra8_board_bringup_led2,
    };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbfs_clock_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_cgc_usbhs_pll_enable() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usb_port_init(abi.k_ra8_board_usb_port_fs, abi.k_ra8_board_usb_role_device) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_io_expander_set_usbhs_host_mode() != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_board_usbhs_pwr_set(true) != abi.k_ra8_ok) panicHalt();
    if (abi.ra8_pfs_route_peripheral(abi.k_ra8_board_usbhs_pin_vbus, abi.k_ra8_psel_usb_hs, "hid.hs_vbus") != abi.k_ra8_ok) panicHalt();

    abi.ra8_isr_globals_enable();
    abi._tx_initialize_kernel_enter();
    panicHalt();
}
