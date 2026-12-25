//! Host-side write+read OSPI verification ladder & console helpers for usb_selftest_ospi_rw.

const abi = @import("example_helpers").usb_api;
const app_cfg = @import("cfg.zig");

const k_hex_chars_u16: u8 = 4;
const k_hex_chars_u32: u8 = 8;
const k_dec_chars_u32: usize = 10;

const k_phase_init: u32 = 1;
const k_phase_enum: u32 = 2;
const k_phase_verify: u32 = 3;
const k_phase_pass: u32 = 4;

var s_dbg_phase: u32 = 0;
var s_dbg_luns_ok: u32 = 0;
var s_dbg_max_lun: u32 = 0;
var s_dbg_mismatch: u32 = app_cfg.k_ospirw_no_mismatch;
var s_dbg_pass_count: u32 = 0;
var s_wbuf: [app_cfg.k_ospirw_burst_bytes]u8 = @splat(0);
var s_burst: [app_cfg.k_ospirw_burst_bytes]u8 = @splat(0);
var s_expect: [app_cfg.k_ospirw_block_size]u8 = @splat(0);

fn patternFill(lun: u32, lba: u32, out: []u8) void {
    for (out, 0..) |*slot, i| {
        const idx: u32 = @intCast(i);
        slot.* = @truncate((lun * app_cfg.k_ospirw_pat_lun_mul) + (lba * app_cfg.k_ospirw_pat_lba_mul) + idx + app_cfg.k_ospirw_pat_bias);
    }
}

fn nibbleToHex(nibble: u32) u8 {
    return if (nibble < 10) @intCast('0' + nibble) else @intCast('A' + nibble - 10);
}

fn cStrSlice(text: [*:0]const u8) []const u8 {
    var len: usize = 0;
    while (len < app_cfg.k_ospirw_print_cap and text[len] != 0) : (len += 1) {}
    return text[0..len];
}

fn printStr(text: []const u8) u32 {
    return abi.ra8_board_uart_console_write(text.ptr, text.len);
}

fn printDec(value: u32) u32 {
    var scratch: [k_dec_chars_u32]u8 = @splat(0);
    var out: [k_dec_chars_u32]u8 = @splat(0);
    var v = value;
    if (v == 0) {
        out[0] = '0';
        return abi.ra8_board_uart_console_write(&out, 1);
    }
    var count: usize = 0;
    while (v != 0 and count < k_dec_chars_u32) : (count += 1) {
        scratch[count] = @intCast('0' + (v % 10));
        v /= 10;
    }
    for (0..count) |i| {
        out[i] = scratch[count - 1 - i];
    }
    return abi.ra8_board_uart_console_write(&out, count);
}

fn printHex(value: u32, digits: u8) u32 {
    var out: [k_hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > k_hex_chars_u32) k_hex_chars_u32 else digits;
    for (0..width) |i| {
        const shift: u5 = @intCast((width - 1 - @as(u8, @intCast(i))) * 4);
        out[i] = nibbleToHex((value >> shift) & 0xF);
    }
    return abi.ra8_board_uart_console_write(&out, width);
}

fn printFail(what: [*:0]const u8, err: u32) void {
    _ = printStr("ra8d2 ospirw: FAIL ");
    _ = printStr(cStrSlice(what));
    _ = printStr(" err=0x");
    _ = printHex(err, k_hex_chars_u32);
    _ = printStr("\r\n");
}

fn writeDisk(lun: u32) u32 {
    var blk: u32 = 0;
    while (blk < app_cfg.k_ospirw_sectors) : (blk += app_cfg.k_ospirw_burst_blocks) {
        for (0..app_cfg.k_ospirw_burst_blocks) |s| {
            patternFill(lun, blk + @as(u32, @intCast(s)), s_wbuf[s * app_cfg.k_ospirw_block_size ..][0..app_cfg.k_ospirw_block_size]);
        }
        const err = abi.ra8_usb_hmsc_write10(@intCast(lun), blk, app_cfg.k_ospirw_burst_blocks, &s_wbuf);
        if (err != abi.k_ra8_ok) {
            printFail("WRITE(10)", err);
            return err;
        }
    }
    return abi.k_ra8_ok;
}

fn verifyOne(lun: u32) u32 {
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var err = abi.ra8_usb_hmsc_read_capacity(@intCast(lun), &block_count, &block_size);
    if (err != abi.k_ra8_ok) {
        printFail("read_capacity", err);
        return err;
    }
    if (block_count != app_cfg.k_ospirw_sectors) {
        printFail("capacity mismatch", abi.k_ra8_err_invalid_size);
        return abi.k_ra8_err_invalid_size;
    }
    var blk: u32 = 0;
    while (blk < app_cfg.k_ospirw_sectors) : (blk += app_cfg.k_ospirw_burst_blocks) {
        err = abi.ra8_usb_hmsc_read10(@intCast(lun), blk, app_cfg.k_ospirw_burst_blocks, &s_burst);
        if (err != abi.k_ra8_ok) {
            printFail("READ(10)", err);
            return err;
        }
        for (0..app_cfg.k_ospirw_burst_blocks) |s| {
            const idx: u32 = @intCast(s);
            patternFill(lun, blk + idx, &s_expect);
            const boff = s * app_cfg.k_ospirw_block_size;
            for (s_burst[boff..][0..app_cfg.k_ospirw_block_size], s_expect) |g, w| {
                if (g != w) {
                    @as(*volatile u32, &s_dbg_mismatch).* = (lun << 24) | (blk + idx);
                    printFail("LUN data mismatch", abi.k_ra8_err_invalid_state);
                    return abi.k_ra8_err_invalid_state;
                }
            }
        }
    }
    return abi.k_ra8_ok;
}

fn printLunOk(lun: u32) u32 {
    var err = printStr("ra8d2 ospirw: LUN ");
    if (err != abi.k_ra8_ok) return err;
    err = printDec(lun);
    if (err != abi.k_ra8_ok) return err;
    return printStr(" OK (64 sectors, write+read verified)\r\n");
}

fn hostEnumerate(device: *abi.HmscDevice) u32 {
    @as(*volatile u32, &s_dbg_phase).* = k_phase_enum;
    var err: u32 = abi.ra8_usb_hmsc_enumerate(device);
    if (err != abi.k_ra8_ok) {
        printFail("enumerate", err);
        _ = abi.ra8_usb_hmsc_close();
        return err;
    }
    @as(*volatile u32, &s_dbg_max_lun).* = device.max_lun;
    err = printStr("ra8d2 ospirw: enumerated pid=0x");
    if (err != abi.k_ra8_ok) return err;
    err = printHex(device.product_id, k_hex_chars_u16);
    if (err != abi.k_ra8_ok) return err;
    err = printStr(", GET_MAX_LUN=");
    if (err != abi.k_ra8_ok) return err;
    err = printDec(device.max_lun);
    if (err != abi.k_ra8_ok) return err;
    return printStr("\r\n");
}

fn hostPass() u32 {
    @as(*volatile u32, &s_dbg_phase).* = k_phase_init;
    var err = printStr("ra8d2 ospirw: host up on USB-HS, probing the loop...\r\n");
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_usb_hmsc_init(abi.k_ra8_usb_speed_hs);
    if (err != abi.k_ra8_ok) {
        printFail("host init", err);
        return err;
    }
    var device: abi.HmscDevice = .{};
    err = hostEnumerate(&device);
    if (err != abi.k_ra8_ok) return err;
    @as(*volatile u32, &s_dbg_phase).* = k_phase_verify;
    @as(*volatile u32, &s_dbg_luns_ok).* = 0;
    for (0..app_cfg.k_ospirw_count) |lun| {
        const l: u32 = @intCast(lun);
        err = writeDisk(l);
        if (err != abi.k_ra8_ok) {
            _ = abi.ra8_usb_hmsc_close();
            return err;
        }
        err = verifyOne(l);
        if (err != abi.k_ra8_ok) {
            _ = abi.ra8_usb_hmsc_close();
            return err;
        }
        @as(*volatile u32, &s_dbg_luns_ok).* += 1;
        err = printLunOk(l);
        if (err != abi.k_ra8_ok) return err;
    }
    @as(*volatile u32, &s_dbg_phase).* = k_phase_pass;
    @as(*volatile u32, &s_dbg_pass_count).* += 1;
    err = printStr("ra8d2 ospirw: USB SELFTEST WRITABLE-OSPI PASS\r\n");
    if (err != abi.k_ra8_ok) return err;
    _ = abi.ra8_board_led_on(abi.k_ra8_board_led2);
    return abi.k_ra8_ok;
}

pub fn ospirwHostWorker(_: u32) callconv(.c) void {
    _ = abi._tx_thread_sleep(app_cfg.k_ospirw_boot_wait_ticks);
    while (true) {
        if (hostPass() == abi.k_ra8_ok) break;
        _ = abi._tx_thread_sleep(app_cfg.k_ospirw_retry_ticks);
    }
    while (true) _ = abi._tx_thread_sleep(app_cfg.k_ospirw_idle_ticks);
}
