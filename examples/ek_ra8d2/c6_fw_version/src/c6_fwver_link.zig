//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Transaction pump for c6_fw_version over the esp-hosted SPI vtable.

const con = @import("c6_fwver_console.zig");
const c6proto = @import("ra8_c6proto");

pub const C6FwverSink = *const fn (u8, u8, [*]const u8, u16) callconv(.c) bool;

const HostedTransportCtx = extern struct {
    tx_buf: [*]u8,
    tx_buf_size: u32,
    rx_buf: [*]u8,
};

const HostedConfig = extern struct {
    funcs: [*]const u8,
};

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 0x103;
const k_ra8_err_invalid_size: u16 = 0x105;
const k_ra8_err_not_initialized: u16 = 0x10F;
const k_ra8_err_hw_timeout: u16 = 0x203;
const k_ra8_err_spi_error: u16 = 0x402;
const k_ra8_err_null_ptr: u16 = 0x504;

const ESP_MAX_IF: u8 = 8;
const ESP_PRIV_IF: u8 = 5;
const ESP_PRIV_EVENT_INIT: u8 = 0x22;
const H_GPIO_HANDSHAKE_Port: ?*anyopaque = @ptrFromInt(0);
const H_GPIO_HANDSHAKE_Pin: u32 = 6;
const H_HS_VAL_ACTIVE: i32 = 1;
const RET_OK: i32 = 0;

const k_c6_fwver_frame_bytes: usize = 1600;
const k_c6_fwver_hdr_bytes: u16 = 12;
const k_c6_fwver_max_payload: u16 = 1588;
const k_c6_fwver_dma_align: usize = 64;
const k_c6_fwver_hs_wait_ms: u16 = 200;
const k_c6_fwver_hs_poll_ms: u16 = 1;
const k_c6_fwver_hs_giveup: u16 = 3;
const k_c6_fwver_gap_ms: u32 = 2;
const k_c6_fwver_tx_max: u16 = 512;
const k_c6_fwver_priv_hdr_bytes: u16 = 2;

const g_h: *HostedConfig = @ptrCast(@alignCast(&c6proto.esp_port.types.g_h));
const ra8_esp_hosted_port_is_ready = c6proto.esp_port.port.ra8_esp_hosted_port_is_ready;

var s_c6_fwver_tx: [k_c6_fwver_frame_bytes]u8 align(k_c6_fwver_dma_align) = @splat(0);
var s_c6_fwver_rx: [k_c6_fwver_frame_bytes]u8 align(k_c6_fwver_dma_align) = @splat(0);

fn msleepVtable(ms: u32) void {
    const MsleepFn = *const fn (u32) callconv(.c) u32;
    const f: MsleepFn = @as(*const MsleepFn, @ptrCast(@alignCast(&g_h.funcs[44]))).*;
    _ = f(@intCast(ms));
}

fn readGpioVtable(port: ?*anyopaque, pin: u32) i32 {
    const ReadGpioFn = *const fn (?*anyopaque, u32) callconv(.c) i32;
    const f: ReadGpioFn = @as(*const ReadGpioFn, @ptrCast(@alignCast(&g_h.funcs[144]))).*;
    return @intCast(f(port, pin));
}

fn doBusTransferVtable(ctx: *HostedTransportCtx) i32 {
    const TransferFn = *const fn (*HostedTransportCtx) callconv(.c) i32;
    const f: TransferFn = @as(*const TransferFn, @ptrCast(@alignCast(&g_h.funcs[172]))).*;
    return @intCast(f(ctx));
}

fn readLe16(buf: [*]const u8, off: usize) u16 {
    return @as(u16, buf[off]) | (@as(u16, buf[off + 1]) << 8);
}

fn writeLe16(buf: [*]u8, off: usize, val: u16) void {
    buf[off] = @truncate(val);
    buf[off + 1] = @truncate(val >> 8);
}

fn computeChecksum(buf: [*]const u8, len: u16) u16 {
    var sum: u16 = 0;
    for (0..len) |i| sum +%= buf[i];
    return sum;
}

fn txFiller() void {
    @memset(&s_c6_fwver_tx, 0);
    s_c6_fwver_tx[0] = ESP_MAX_IF & 0x0F;
}

fn txFrame(if_type: u8, if_num: u8, payload: [*]const u8, len: u16) void {
    @memset(&s_c6_fwver_tx, 0);
    s_c6_fwver_tx[0] = (if_type & 0x0F) | ((if_num & 0x0F) << 4);
    writeLe16(&s_c6_fwver_tx, 2, len);
    writeLe16(&s_c6_fwver_tx, 4, k_c6_fwver_hdr_bytes);
    @memcpy(s_c6_fwver_tx[k_c6_fwver_hdr_bytes..][0..len], payload[0..len]);
    writeLe16(&s_c6_fwver_tx, 6, computeChecksum(&s_c6_fwver_tx, k_c6_fwver_hdr_bytes + len));
}

fn waitHandshake() bool {
    var waited: u16 = 0;
    while (waited < k_c6_fwver_hs_wait_ms) : (waited += k_c6_fwver_hs_poll_ms) {
        if (readGpioVtable(H_GPIO_HANDSHAKE_Port, H_GPIO_HANDSHAKE_Pin) == H_HS_VAL_ACTIVE) return true;
        msleepVtable(k_c6_fwver_hs_poll_ms);
    }
    return false;
}

fn rxChecksum(span: u16) u16 {
    const saved = readLe16(&s_c6_fwver_rx, 6);
    writeLe16(&s_c6_fwver_rx, 6, 0);
    const calc = computeChecksum(&s_c6_fwver_rx, span);
    writeLe16(&s_c6_fwver_rx, 6, saved);
    return calc;
}

fn printReject(why: [:0]const u8, calc: u16) void {
    con.c6_fwver_puts("c6_fwver: dropped ");
    con.c6_fwver_puts(why);
    con.c6_fwver_puts(" if_type=");
    con.c6_fwver_put_u32(s_c6_fwver_rx[0] & 0x0F);
    con.c6_fwver_puts(" if_num=");
    con.c6_fwver_put_u32((s_c6_fwver_rx[0] >> 4) & 0x0F);
    con.c6_fwver_puts(" flags=0x");
    con.c6_fwver_put_hex(s_c6_fwver_rx[1], con.k_c6_fwver_hex_byte);
    con.c6_fwver_puts(" len=");
    con.c6_fwver_put_u32(readLe16(&s_c6_fwver_rx, 2));
    con.c6_fwver_puts(" offset=");
    con.c6_fwver_put_u32(readLe16(&s_c6_fwver_rx, 4));
    con.c6_fwver_puts(" seq=");
    con.c6_fwver_put_u32(readLe16(&s_c6_fwver_rx, 8));
    con.c6_fwver_puts(" pkt_type=0x");
    con.c6_fwver_put_hex(s_c6_fwver_rx[11], con.k_c6_fwver_hex_byte);
    con.c6_fwver_puts(" csum=0x");
    con.c6_fwver_put_hex(readLe16(&s_c6_fwver_rx, 6), con.k_c6_fwver_hex_word);
    con.c6_fwver_puts(" calc=0x");
    con.c6_fwver_put_hex(calc, con.k_c6_fwver_hex_word);
    con.c6_fwver_puts(" raw=");
    for (0..k_c6_fwver_hdr_bytes) |i| con.c6_fwver_put_hex(s_c6_fwver_rx[i], con.k_c6_fwver_hex_byte);
    con.c6_fwver_puts("\r\n");
}

fn ifnumDefect(calc: u16, stated: u16) bool {
    const contrib: u16 = @as(u16, (s_c6_fwver_rx[0] >> 4) & 0x0F) << 4;
    return contrib != 0 and (calc -% stated) == contrib;
}

fn privInitTolerable(calc: u16, stated: u16, off: u16, len: u16) bool {
    if (!ifnumDefect(calc, stated)) return false;
    if ((s_c6_fwver_rx[0] & 0x0F) != ESP_PRIV_IF or len < k_c6_fwver_priv_hdr_bytes) return false;
    const evt_type = s_c6_fwver_rx[off];
    const evt_bytes: u16 = s_c6_fwver_rx[off + 1];
    return evt_type == ESP_PRIV_EVENT_INIT and (evt_bytes + k_c6_fwver_priv_hdr_bytes) <= len;
}

fn rxDispatch(sink: ?C6FwverSink, stats: *con.C6FwverPumpStats) bool {
    const if_type = s_c6_fwver_rx[0] & 0x0F;
    const if_num = (s_c6_fwver_rx[0] >> 4) & 0x0F;
    const len = readLe16(&s_c6_fwver_rx, 2);
    const off = readLe16(&s_c6_fwver_rx, 4);
    const csum = readLe16(&s_c6_fwver_rx, 6);
    if (len == 0) {
        stats.idle += 1;
        return false;
    }
    if (off != k_c6_fwver_hdr_bytes or len > k_c6_fwver_max_payload) {
        stats.malformed += 1;
        printReject("malformed", 0);
        return false;
    }
    const calc = rxChecksum(off + len);
    if (calc != csum) {
        if (privInitTolerable(calc, csum, off, len)) {
            stats.ifnum_defect += 1;
            con.c6_fwver_puts("c6_fwver: tolerated bootup ESP_PRIV_IF INIT (if_num=0 checksum; RA8FW-276)\r\n");
        } else {
            stats.bad_checksum += 1;
            printReject("bad-checksum", calc);
            if (ifnumDefect(calc, csum)) {
                stats.ifnum_defect += 1;
                con.c6_fwver_puts("c6_fwver:   ^ explained: if_num checksum mismatch outside bootup INIT\r\n");
            }
            return false;
        }
    }
    stats.frames += 1;
    if (sink) |cb| return cb(if_type, if_num, s_c6_fwver_rx[off..].ptr, len);
    return false;
}

pub fn c6_fwver_link_pump(
    if_type: u8,
    if_num: u8,
    payload_opt: ?[*]const u8,
    payload_len: u16,
    max_transfers: u16,
    sink: ?C6FwverSink,
    stats_opt: ?*con.C6FwverPumpStats,
) callconv(.c) u16 {
    const stats = stats_opt orelse return k_ra8_err_null_ptr;
    if (payload_len != 0 and payload_opt == null) return k_ra8_err_null_ptr;
    if (max_transfers == 0) return k_ra8_err_invalid_arg;
    if (payload_len > k_c6_fwver_tx_max) return k_ra8_err_invalid_size;
    if (!ra8_esp_hosted_port_is_ready()) return k_ra8_err_not_initialized;

    stats.* = .{};
    var tx_pending = payload_len != 0;
    var ctx = HostedTransportCtx{
        .tx_buf = &s_c6_fwver_tx,
        .tx_buf_size = k_c6_fwver_frame_bytes,
        .rx_buf = &s_c6_fwver_rx,
    };
    var timeouts: u16 = 0;
    for (0..max_transfers) |_| {
        if (!waitHandshake()) {
            stats.hs_timeouts += 1;
            timeouts += 1;
            if (timeouts >= k_c6_fwver_hs_giveup) break;
            continue;
        }
        timeouts = 0;
        if (tx_pending) {
            const payload = payload_opt orelse return k_ra8_err_null_ptr;
            txFrame(if_type, if_num, payload, payload_len);
            tx_pending = false;
        } else {
            txFiller();
        }
        if (doBusTransferVtable(&ctx) != RET_OK) {
            stats.bus_error = true;
            return k_ra8_err_spi_error;
        }
        stats.transfers += 1;
        if (rxDispatch(sink, stats)) {
            stats.sink_stopped = true;
            return k_ra8_ok;
        }
        msleepVtable(k_c6_fwver_gap_ms);
    }
    return if (stats.transfers == 0) k_ra8_err_hw_timeout else k_ra8_ok;
}
