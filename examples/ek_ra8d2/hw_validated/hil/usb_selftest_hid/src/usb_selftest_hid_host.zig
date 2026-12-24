//! Host-side self-test ladder for usb_selftest_hid.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");
const con = @import("usb_selftest_hid_console.zig");

const k_phase_init: u32 = 1;
const k_phase_enum: u32 = 2;
const k_phase_verify: u32 = 3;
const k_phase_pass: u32 = 4;

const k_bm_std_dev_in: u8 = 0x80;
const k_bm_std_dev_out: u8 = 0x00;
const k_breq_get_desc: u8 = 0x06;
const k_breq_set_addr: u8 = 0x05;
const k_breq_set_config: u8 = 0x09;
const k_desc_device: u16 = 0x01;
const k_dev_desc_len: u16 = 18;
const k_off_dev_pid: usize = 10;
const k_config_value: u16 = 1;

const k_vbus_settle_ms: u32 = 200;
const k_attach_to_ms: u32 = 2000;
const k_debounce_ms: u32 = 500;
const k_reset_hold_ms: u32 = 50;
const k_recovery_ms: u32 = 20;
const k_addr_settle_ms: u32 = 5;
const k_enum_tries: u8 = 8;
const k_attach_spin: u32 = 50_000_000;

var s_dbg_phase: u32 = 0;
var s_dbg_rounds_ok: u32 = 0;
var s_dbg_pid: u32 = 0;
var s_dbg_mismatch: u32 = abi.k_hid_no_mismatch;
var s_dbg_pass_count: u32 = 0;
var s_dbg_last_seq: u32 = 0;
var s_expect_buf: [abi.k_hid_read_buf]u8 = @splat(0);
var s_rx_buf: [abi.k_hid_read_buf]u8 = @splat(0);

fn ctrlGetDevDesc(desc: []u8) u32 {
    const setup: abi.UsbSetup = .{
        .bm_request_type = k_bm_std_dev_in,
        .b_request = k_breq_get_desc,
        .w_value = k_desc_device << 8,
        .w_length = k_dev_desc_len,
    };
    var rx: u16 = 0;
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, desc.ptr, k_dev_desc_len, &rx);
    if (err != abi.k_ra8_ok) return err;
    return if (rx == k_dev_desc_len) abi.k_ra8_ok else abi.k_ra8_err_hw_error;
}

fn enumHunt(desc: []u8) u32 {
    abi.ra8_delay_ms(k_vbus_settle_ms);
    const t0 = abi.ra8_time_ms();
    var spin: u32 = 0;
    while (spin < k_attach_spin) : (spin += 1) {
        if (abi.ra8_usb_host_line_state(abi.k_ra8_usb_speed_hs) != 0) break;
        if ((abi.ra8_time_ms() -% t0) > k_attach_to_ms) break;
    }
    abi.ra8_delay_ms(k_debounce_ms);
    var err: u32 = abi.k_ra8_err_hw_timeout;
    for (0..k_enum_tries) |_| {
        _ = abi.ra8_usb_host_bus_reset(abi.k_ra8_usb_speed_hs, true);
        abi.ra8_delay_ms(k_reset_hold_ms);
        _ = abi.ra8_usb_host_bus_reset(abi.k_ra8_usb_speed_hs, false);
        _ = abi.ra8_usb_host_set_uact(abi.k_ra8_usb_speed_hs, true);
        abi.ra8_delay_ms(k_recovery_ms);
        _ = abi.ra8_usb_host_set_target(abi.k_ra8_usb_speed_hs, 0);
        err = ctrlGetDevDesc(desc);
        if (err == abi.k_ra8_ok) return abi.k_ra8_ok;
    }
    return err;
}

fn enumSetAddress() u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = k_bm_std_dev_out, .b_request = k_breq_set_addr, .w_value = abi.k_hid_dev_addr };
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, null, 0, null);
    if (err != abi.k_ra8_ok) return err;
    abi.ra8_delay_ms(k_addr_settle_ms);
    return abi.ra8_usb_host_set_target(abi.k_ra8_usb_speed_hs, abi.k_hid_dev_addr);
}

fn enumSetConfig() u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = k_bm_std_dev_out, .b_request = k_breq_set_config, .w_value = k_config_value };
    return abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, null, 0, null);
}

fn openPipes() u32 {
    return abi.ra8_usb_host_pipe_setup(abi.k_ra8_usb_speed_hs, abi.k_hid_pipe_in, abi.k_hid_dev_addr, abi.k_hid_ep_in_num, true, abi.k_hid_mps);
}

fn enumerate(out_pid: *u32) u32 {
    var desc: [k_dev_desc_len]u8 = @splat(0);
    var err = enumHunt(&desc);
    if (err != abi.k_ra8_ok) {
        con.printFail("enumerate", err);
        return err;
    }
    out_pid.* = @as(u32, desc[k_off_dev_pid]) | (@as(u32, desc[k_off_dev_pid + 1]) << 8);
    err = enumSetAddress();
    if (err != abi.k_ra8_ok) {
        con.printFail("set_address", err);
        return err;
    }
    err = enumSetConfig();
    if (err != abi.k_ra8_ok) {
        con.printFail("set_config", err);
        return err;
    }
    err = openPipes();
    if (err != abi.k_ra8_ok) con.printFail("open_pipes", err);
    return err;
}

fn printEnum(pid: u32) u32 {
    var err = con.printStr("ra8d2 hid: enumerated pid=0x");
    if (err != abi.k_ra8_ok) return err;
    err = con.printHex(pid, con.k_hex_chars_u16);
    if (err != abi.k_ra8_ok) return err;
    return con.printStr("\r\n");
}

fn printPass() u32 {
    var err = con.printStr("ra8d2 hid: ");
    if (err != abi.k_ra8_ok) return err;
    err = con.printDec(abi.k_hid_rounds);
    if (err != abi.k_ra8_ok) return err;
    return con.printStr(" reports verified -- USB SELFTEST HID PASS\r\n");
}

fn readRound(round: u32) u32 {
    con.fillReportBody(s_expect_buf[0..abi.k_hid_report_len]);
    var rx: u16 = 0;
    const err = abi.ra8_usb_host_bulk_in(abi.k_ra8_usb_speed_hs, abi.k_hid_pipe_in, &s_rx_buf, abi.k_hid_read_buf, &rx);
    if (err != abi.k_ra8_ok) {
        con.printFail("report read", err);
        return err;
    }
    if (rx != abi.k_hid_report_len) {
        @as(*volatile u32, &s_dbg_mismatch).* = round;
        con.printFail("report length", abi.k_ra8_err_invalid_size);
        return abi.k_ra8_err_invalid_size;
    }
    for (s_rx_buf[app_cfg.k_hid_body_idx..abi.k_hid_report_len], s_expect_buf[app_cfg.k_hid_body_idx..abi.k_hid_report_len]) |g, w| {
        if (g != w) {
            @as(*volatile u32, &s_dbg_mismatch).* = round;
            con.printFail("report pattern mismatch", abi.k_ra8_err_invalid_state);
            return abi.k_ra8_err_invalid_state;
        }
    }
    @as(*volatile u32, &s_dbg_last_seq).* = s_rx_buf[app_cfg.k_hid_seq_idx];
    return abi.k_ra8_ok;
}

fn hostPass() u32 {
    @as(*volatile u32, &s_dbg_phase).* = k_phase_init;
    var err = con.printStr("ra8d2 hid: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_host_init(abi.k_ra8_usb_speed_hs);
    if (err != abi.k_ra8_ok) {
        con.printFail("host init", err);
        return err;
    }
    @as(*volatile u32, &s_dbg_phase).* = k_phase_enum;
    var pid: u32 = 0;
    err = enumerate(&pid);
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
        return err;
    }
    @as(*volatile u32, &s_dbg_pid).* = pid;
    err = printEnum(pid);
    if (err != abi.k_ra8_ok) return err;

    @as(*volatile u32, &s_dbg_phase).* = k_phase_verify;
    @as(*volatile u32, &s_dbg_rounds_ok).* = 0;
    for (0..abi.k_hid_rounds) |r| {
        err = readRound(@intCast(r));
        if (err != abi.k_ra8_ok) {
            _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
            return err;
        }
        @as(*volatile u32, &s_dbg_rounds_ok).* += 1;
    }
    @as(*volatile u32, &s_dbg_phase).* = k_phase_pass;
    @as(*volatile u32, &s_dbg_pass_count).* += 1;
    err = printPass();
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}

pub fn hidHostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(abi.k_hid_boot_wait_ticks);
    while (true) {
        if (hostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(abi.k_hid_retry_ticks);
    }
    while (true) _ = abi._tx_thread_sleep(abi.k_hid_idle_ticks);
}
