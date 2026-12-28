//! Host-side self-test ladder, console formatters, and DFU image pattern for usb_selftest_dfu.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");

const hex_chars_u16: u8 = 4;
const hex_chars_u32: u8 = 8;
const dec_chars_u32: usize = 10;

const phase_init: u32 = 1;
const phase_enum: u32 = 2;
const phase_download: u32 = 3;
const phase_upload: u32 = 4;
const phase_pass: u32 = 5;

const bm_std_dev_in: u8 = 0x80;
const bm_std_dev_out: u8 = 0x00;
const bm_class_if_out: u8 = 0x21;
const bm_class_if_in: u8 = 0xA1;
const breq_get_desc: u8 = 0x06;
const breq_set_addr: u8 = 0x05;
const breq_set_config: u8 = 0x09;
const breq_dnload: u8 = 0x01;
const breq_upload: u8 = 0x02;
const breq_getstatus: u8 = 0x03;
const breq_abort: u8 = 0x06;
const desc_device: u16 = 0x01;
const dev_desc_len: u16 = 18;
const off_dev_pid: usize = 10;
const getstatus_len: u16 = 6;
const off_status_state: usize = 4;
const state_dnload_idle: u8 = 5;
const state_idle: u8 = 2;

const vbus_settle_ms: u32 = 200;
const attach_to_ms: u32 = 2000;
const debounce_ms: u32 = 500;
const reset_hold_ms: u32 = 50;
const recovery_ms: u32 = 20;
const addr_settle_ms: u32 = 5;
const status_poll_ms: u32 = 2;
const status_tries: u32 = 50;
const enum_tries: u8 = 8;
const attach_spin: u32 = 50_000_000;

var dbg_phase: u32 = 0;
var dbg_pid: u32 = 0;
var dbg_blocks_ok: u32 = 0;
var dbg_mismatch: u32 = app_cfg.dfu_no_mismatch;
var dbg_pass_count: u32 = 0;

fn patternFill(block: u32, out: []u8) void {
    for (out, 0..) |*slot, i| {
        const idx: u32 = @intCast(i);
        slot.* = @truncate((block * app_cfg.dfu_pat_blk_mul) + (idx * app_cfg.dfu_pat_idx_mul) + app_cfg.dfu_pat_bias);
    }
}

fn nibbleToHex(nibble: u32) u8 {
    return if (nibble < 10) @intCast('0' + nibble) else @intCast('A' + nibble - 10);
}

fn printStr(text: []const u8) u32 {
    return abi.ra8_board_uart_console_write(text.ptr, text.len);
}

fn printHex(value: u32, digits: u8) u32 {
    var out: [hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > hex_chars_u32) hex_chars_u32 else digits;
    for (0..width) |i| {
        const shift: u5 = @intCast((width - 1 - @as(u8, @intCast(i))) * 4);
        out[i] = nibbleToHex((value >> shift) & 0xF);
    }
    return abi.ra8_board_uart_console_write(&out, width);
}

fn printDec(value: u32) u32 {
    var scratch: [dec_chars_u32]u8 = @splat(0);
    var out: [dec_chars_u32]u8 = @splat(0);
    var v = value;
    if (v == 0) {
        out[0] = '0';
        return abi.ra8_board_uart_console_write(&out, 1);
    }
    var count: usize = 0;
    while (v != 0 and count < dec_chars_u32) : (count += 1) {
        scratch[count] = @intCast('0' + (v % 10));
        v /= 10;
    }
    for (0..count) |i| {
        out[i] = scratch[count - 1 - i];
    }
    return abi.ra8_board_uart_console_write(&out, count);
}

fn printFail(what: []const u8, err: u32) void {
    _ = printStr("ra8d2 dfu: FAIL ");
    _ = printStr(what);
    _ = printStr(" err=0x");
    _ = printHex(err, hex_chars_u32);
    _ = printStr("\r\n");
}

fn ctrlGetDevDesc(desc: []u8) u32 {
    const setup: abi.UsbSetup = .{
        .bm_request_type = bm_std_dev_in,
        .b_request = breq_get_desc,
        .w_value = desc_device << 8,
        .w_length = dev_desc_len,
    };
    var rx: u16 = 0;
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, desc.ptr, dev_desc_len, &rx);
    if (err != abi.k_ra8_ok) return err;
    return if (rx == dev_desc_len) abi.k_ra8_ok else abi.k_ra8_err_hw_error;
}

fn enumHunt(desc: []u8) u32 {
    abi.ra8_delay_ms(vbus_settle_ms);
    const t0 = abi.ra8_time_ms();
    var spin: u32 = 0;
    while (spin < attach_spin) : (spin += 1) {
        if (abi.ra8_usb_host_line_state(abi.k_ra8_usb_speed_hs) != 0) break;
        if ((abi.ra8_time_ms() -% t0) > attach_to_ms) break;
    }
    abi.ra8_delay_ms(debounce_ms);
    var err: u32 = abi.k_ra8_err_hw_timeout;
    for (0..enum_tries) |_| {
        _ = abi.ra8_usb_host_bus_reset(abi.k_ra8_usb_speed_hs, true);
        abi.ra8_delay_ms(reset_hold_ms);
        _ = abi.ra8_usb_host_bus_reset(abi.k_ra8_usb_speed_hs, false);
        _ = abi.ra8_usb_host_set_uact(abi.k_ra8_usb_speed_hs, true);
        abi.ra8_delay_ms(recovery_ms);
        _ = abi.ra8_usb_host_set_target(abi.k_ra8_usb_speed_hs, 0);
        err = ctrlGetDevDesc(desc);
        if (err == abi.k_ra8_ok) return abi.k_ra8_ok;
    }
    return err;
}

fn enumSetAddress() u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = bm_std_dev_out, .b_request = breq_set_addr, .w_value = app_cfg.dfu_dev_addr };
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, null, 0, null);
    if (err != abi.k_ra8_ok) return err;
    abi.ra8_delay_ms(addr_settle_ms);
    return abi.ra8_usb_host_set_target(abi.k_ra8_usb_speed_hs, app_cfg.dfu_dev_addr);
}

fn enumSetConfig() u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = bm_std_dev_out, .b_request = breq_set_config, .w_value = app_cfg.dfu_config_val };
    return abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, null, 0, null);
}

fn getStatus(out_state: *u8) u32 {
    var status: [getstatus_len]u8 = @splat(0);
    const setup: abi.UsbSetup = .{ .bm_request_type = bm_class_if_in, .b_request = breq_getstatus, .w_index = app_cfg.dfu_intf, .w_length = getstatus_len };
    var rx: u16 = 0;
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, &status, getstatus_len, &rx);
    if (err != abi.k_ra8_ok) return err;
    if (rx != getstatus_len) return abi.k_ra8_err_hw_error;
    out_state.* = status[off_status_state];
    return abi.k_ra8_ok;
}

fn waitState(want_state: u8) u32 {
    for (0..status_tries) |_| {
        var state: u8 = 0;
        const err = getStatus(&state);
        if (err != abi.k_ra8_ok) return err;
        if (state == want_state) return abi.k_ra8_ok;
        abi.ra8_delay_ms(status_poll_ms);
    }
    return abi.k_ra8_err_hw_timeout;
}

fn dnloadBlock(block: u16, data: []u8) u32 {
    const setup: abi.UsbSetup = .{ .bm_request_type = bm_class_if_out, .b_request = breq_dnload, .w_value = block, .w_index = app_cfg.dfu_intf, .w_length = @intCast(data.len) };
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, data.ptr, @intCast(data.len), null);
    if (err != abi.k_ra8_ok) return err;
    return waitState(state_dnload_idle);
}

fn downloadAll() u32 {
    var block: [app_cfg.dfu_xfer_size]u8 = @splat(0);
    for (0..app_cfg.dfu_blocks) |b| {
        patternFill(@intCast(b), &block);
        const err = dnloadBlock(@intCast(b), &block);
        if (err != abi.k_ra8_ok) return err;
    }
    const setup: abi.UsbSetup = .{ .bm_request_type = bm_class_if_out, .b_request = breq_abort, .w_index = app_cfg.dfu_intf };
    const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, null, 0, null);
    if (err != abi.k_ra8_ok) return err;
    return waitState(state_idle);
}

fn uploadVerify() u32 {
    @as(*volatile u32, &dbg_blocks_ok).* = 0;
    var got: [app_cfg.dfu_xfer_size]u8 = @splat(0);
    var want: [app_cfg.dfu_xfer_size]u8 = @splat(0);
    for (0..app_cfg.dfu_blocks) |b| {
        @memset(&got, 0);
        const setup: abi.UsbSetup = .{ .bm_request_type = bm_class_if_in, .b_request = breq_upload, .w_value = @intCast(b), .w_index = app_cfg.dfu_intf, .w_length = app_cfg.dfu_xfer_size };
        var rx: u16 = 0;
        const err = abi.ra8_usb_host_control_xfer(abi.k_ra8_usb_speed_hs, &setup, &got, app_cfg.dfu_xfer_size, &rx);
        if (err != abi.k_ra8_ok) return err;
        if (rx != app_cfg.dfu_xfer_size) {
            @as(*volatile u32, &dbg_mismatch).* = @intCast(b);
            return abi.k_ra8_err_invalid_size;
        }
        patternFill(@intCast(b), &want);
        for (got, want) |g, w| {
            if (g != w) {
                @as(*volatile u32, &dbg_mismatch).* = @intCast(b);
                return abi.k_ra8_err_invalid_state;
            }
        }
        @as(*volatile u32, &dbg_blocks_ok).* += 1;
    }
    return abi.k_ra8_ok;
}

fn hostEnumerate() u32 {
    @as(*volatile u32, &dbg_phase).* = phase_enum;
    var desc: [dev_desc_len]u8 = @splat(0);
    var err = enumHunt(&desc);
    if (err != abi.k_ra8_ok) {
        printFail("enumerate", err);
        _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
        return err;
    }
    const pid = @as(u32, desc[off_dev_pid]) | (@as(u32, desc[off_dev_pid + 1]) << 8);
    @as(*volatile u32, &dbg_pid).* = pid;
    err = enumSetAddress();
    if (err != abi.k_ra8_ok) {
        printFail("set_address", err);
        _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
        return err;
    }
    err = enumSetConfig();
    if (err != abi.k_ra8_ok) {
        printFail("set_config", err);
        _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
        return err;
    }
    err = printStr("ra8d2 dfu: enumerated pid=0x");
    if (err == abi.k_ra8_ok) err = printHex(pid, hex_chars_u16);
    if (err == abi.k_ra8_ok) err = printStr("\r\n");
    return err;
}

pub fn dfuHostPass() u32 {
    @as(*volatile u32, &dbg_phase).* = phase_init;
    var err = printStr("ra8d2 dfu: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_host_init(abi.k_ra8_usb_speed_hs);
    if (err != abi.k_ra8_ok) {
        printFail("host init", err);
        return err;
    }
    err = hostEnumerate();
    if (err != abi.k_ra8_ok) return err;
    @as(*volatile u32, &dbg_phase).* = phase_download;
    err = downloadAll();
    if (err != abi.k_ra8_ok) {
        printFail("dnload", err);
        _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
        return err;
    }
    @as(*volatile u32, &dbg_phase).* = phase_upload;
    err = uploadVerify();
    if (err != abi.k_ra8_ok) {
        printFail("upload verify", err);
        _ = abi.ra8_usb_host_deinit(abi.k_ra8_usb_speed_hs);
        return err;
    }
    @as(*volatile u32, &dbg_phase).* = phase_pass;
    @as(*volatile u32, &dbg_pass_count).* += 1;
    err = printStr("ra8d2 dfu: ");
    if (err == abi.k_ra8_ok) err = printDec(app_cfg.dfu_blocks);
    if (err == abi.k_ra8_ok) err = printStr(" blocks downloaded + verified -- USB SELFTEST DFU PASS\r\n");
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}
