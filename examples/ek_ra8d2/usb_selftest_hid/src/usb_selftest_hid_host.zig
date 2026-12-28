//! Host-side self-test ladder for usb_selftest_hid.

const tx_rt = @import("ra8_c6proto").tx_types;
const abi = @import("example_helpers").usb_selftest;
const app_cfg = @import("cfg.zig");
const con = @import("usb_selftest_hid_console.zig");

const phase_init: u32 = 1;
const phase_enum: u32 = 2;
const phase_verify: u32 = 3;
const phase_pass: u32 = 4;

const bm_std_dev_in: u8 = 0x80;
const bm_std_dev_out: u8 = 0x00;
const breq_get_desc: u8 = 0x06;
const breq_set_addr: u8 = 0x05;
const breq_set_config: u8 = 0x09;
const desc_device: u16 = 0x01;
const dev_desc_len: u16 = 18;
const off_dev_pid: usize = 10;
const config_value: u16 = 1;

const vbus_settle_ms: u32 = 200;
const attach_to_ms: u32 = 2000;
const debounce_ms: u32 = 500;
const reset_hold_ms: u32 = 50;
const recovery_ms: u32 = 20;
const addr_settle_ms: u32 = 5;
const enum_tries: u8 = 8;
const attach_spin: u32 = 50_000_000;

var dbg_phase: u32 = 0;
var dbg_rounds_ok: u32 = 0;
var dbg_pid: u32 = 0;
var dbg_mismatch: u32 = abi.hid_no_mismatch;
var dbg_pass_count: u32 = 0;
var dbg_last_seq: u32 = 0;
var expect_buf: [abi.hid_read_buf]u8 = @splat(0);
var rx_buf: [abi.hid_read_buf]u8 = @splat(0);

fn ctrlGetDevDesc(desc: []u8) u32 {
    const setup: abi.UsbSetup = .{
        .bm_request_type = bm_std_dev_in,
        .b_request = breq_get_desc,
        .w_value = desc_device << 8,
        .w_length = dev_desc_len,
    };
    var rx: u16 = 0;
    const err = abi.ra8_usb_host_control_xfer(abi.ra8_usb_speed_hs, &setup, desc.ptr, dev_desc_len, &rx);
    if (err != abi.ok) return err;
    return if (rx == dev_desc_len) abi.ok else abi.hw_error;
}

fn enumHunt(desc: []u8) u32 {
    abi.ra8_delay_ms(vbus_settle_ms);
    const t0 = abi.ra8_time_ms();
    var spin: u32 = 0;
    while (spin < attach_spin) : (spin += 1) {
        if (abi.ra8_usb_host_line_state(abi.ra8_usb_speed_hs) != 0) break;
        if ((abi.ra8_time_ms() -% t0) > attach_to_ms) break;
    }
    abi.ra8_delay_ms(debounce_ms);
    var err: u32 = abi.hw_timeout;
    for (0..enum_tries) |_| {
        _ = abi.ra8_usb_host_bus_reset(abi.ra8_usb_speed_hs, true);
        abi.ra8_delay_ms(reset_hold_ms);
        _ = abi.ra8_usb_host_bus_reset(abi.ra8_usb_speed_hs, false);
        _ = abi.ra8_usb_host_set_uact(abi.ra8_usb_speed_hs, true);
        abi.ra8_delay_ms(recovery_ms);
        _ = abi.ra8_usb_host_set_target(abi.ra8_usb_speed_hs, 0);
        err = ctrlGetDevDesc(desc);
        if (err == abi.ok) return abi.ok;
    }
    return err;
}

fn enumSetAddress() u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = bm_std_dev_out, .b_request = breq_set_addr, .w_value = abi.hid_dev_addr };
    const err = abi.ra8_usb_host_control_xfer(abi.ra8_usb_speed_hs, &setup, null, 0, null);
    if (err != abi.ok) return err;
    abi.ra8_delay_ms(addr_settle_ms);
    return abi.ra8_usb_host_set_target(abi.ra8_usb_speed_hs, abi.hid_dev_addr);
}

fn enumSetConfig() u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = bm_std_dev_out, .b_request = breq_set_config, .w_value = config_value };
    return abi.ra8_usb_host_control_xfer(abi.ra8_usb_speed_hs, &setup, null, 0, null);
}

fn openPipes() u32 {
    return abi.ra8_usb_host_pipe_setup(abi.ra8_usb_speed_hs, abi.hid_pipe_in, abi.hid_dev_addr, abi.hid_ep_in_num, true, abi.hid_mps);
}

fn enumerate(out_pid: *u32) u32 {
    var desc: [dev_desc_len]u8 = @splat(0);
    var err = enumHunt(&desc);
    if (err != abi.ok) {
        con.printFail("enumerate", err);
        return err;
    }
    out_pid.* = @as(u32, desc[off_dev_pid]) | (@as(u32, desc[off_dev_pid + 1]) << 8);
    err = enumSetAddress();
    if (err != abi.ok) {
        con.printFail("set_address", err);
        return err;
    }
    err = enumSetConfig();
    if (err != abi.ok) {
        con.printFail("set_config", err);
        return err;
    }
    err = openPipes();
    if (err != abi.ok) con.printFail("open_pipes", err);
    return err;
}

fn printEnum(pid: u32) u32 {
    var err = con.printStr("ra8d2 hid: enumerated pid=0x");
    if (err != abi.ok) return err;
    err = con.printHex(pid, con.hex_chars_u16);
    if (err != abi.ok) return err;
    return con.printStr("\r\n");
}

fn printPass() u32 {
    var err = con.printStr("ra8d2 hid: ");
    if (err != abi.ok) return err;
    err = con.printDec(abi.hid_rounds);
    if (err != abi.ok) return err;
    return con.printStr(" reports verified -- USB SELFTEST HID PASS\r\n");
}

fn readRound(round: u32) u32 {
    con.fillReportBody(expect_buf[0..abi.hid_report_len]);
    var rx: u16 = 0;
    const err = abi.ra8_usb_host_bulk_in(abi.ra8_usb_speed_hs, abi.hid_pipe_in, &rx_buf, abi.hid_read_buf, &rx);
    if (err != abi.ok) {
        con.printFail("report read", err);
        return err;
    }
    if (rx != abi.hid_report_len) {
        @as(*volatile u32, &dbg_mismatch).* = round;
        con.printFail("report length", abi.invalid_size);
        return abi.invalid_size;
    }
    for (rx_buf[app_cfg.hid_body_idx..abi.hid_report_len], expect_buf[app_cfg.hid_body_idx..abi.hid_report_len]) |g, w| {
        if (g != w) {
            @as(*volatile u32, &dbg_mismatch).* = round;
            con.printFail("report pattern mismatch", abi.invalid_state);
            return abi.invalid_state;
        }
    }
    @as(*volatile u32, &dbg_last_seq).* = rx_buf[app_cfg.hid_seq_idx];
    return abi.ok;
}

fn hostPass() u32 {
    @as(*volatile u32, &dbg_phase).* = phase_init;
    var err = con.printStr("ra8d2 hid: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.ok) return err;
    err = abi.ra8_usb_host_init(abi.ra8_usb_speed_hs);
    if (err != abi.ok) {
        con.printFail("host init", err);
        return err;
    }
    @as(*volatile u32, &dbg_phase).* = phase_enum;
    var pid: u32 = 0;
    err = enumerate(&pid);
    if (err != abi.ok) {
        _ = abi.ra8_usb_host_deinit(abi.ra8_usb_speed_hs);
        return err;
    }
    @as(*volatile u32, &dbg_pid).* = pid;
    err = printEnum(pid);
    if (err != abi.ok) return err;

    @as(*volatile u32, &dbg_phase).* = phase_verify;
    @as(*volatile u32, &dbg_rounds_ok).* = 0;
    for (0..abi.hid_rounds) |r| {
        err = readRound(@intCast(r));
        if (err != abi.ok) {
            _ = abi.ra8_usb_host_deinit(abi.ra8_usb_speed_hs);
            return err;
        }
        @as(*volatile u32, &dbg_rounds_ok).* += 1;
    }
    @as(*volatile u32, &dbg_phase).* = phase_pass;
    @as(*volatile u32, &dbg_pass_count).* += 1;
    err = printPass();
    if (err != abi.ok) return err;
    _ = abi.ra8_board_led_on(abi.ra8_board_led2);
    return abi.ok;
}

pub fn hidHostWorker(_: u32) callconv(.c) void {
    _ = tx_rt._tx_thread_sleep(abi.hid_boot_wait_ticks);
    while (true) {
        if (hostPass() == abi.ok) break;
        _ = tx_rt._tx_thread_sleep(abi.hid_retry_ticks);
    }
    while (true) _ = tx_rt._tx_thread_sleep(abi.hid_idle_ticks);
}
