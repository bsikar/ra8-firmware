//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single esp-hosted transaction, decode, and verdict for c6_hosted_init.

const con = @import("c6_hosted_console.zig");
const c6proto = @import("ra8_c6proto");

const k_c6_hosted_frame_bytes: usize = 1600;
const k_c6_hosted_hdr_bytes: u16 = 12;
const k_c6_hosted_max_payload: u16 = 1588;
const k_c6_hosted_dma_align: usize = 64;
const k_c6_hosted_hex_byte: u8 = 2;
const k_c6_hosted_hex_csum: u8 = 4;
const k_c6_hosted_byte_ones: u8 = 0xFF;
const k_c6_hosted_filler_if_num: u8 = 0x0F;
const ESP_MAX_IF: u8 = 8;
const RET_OK: i32 = 0;

const Fill = enum { mixed, zero, ones };
const Verdict = enum { pass, idle, transfer, zero, ones, offset, length, csum };

const HostedTransportCtx = extern struct {
    tx_buf: [*]u8,
    tx_buf_size: u32,
    rx_buf: [*]u8,
};

const HostedConfig = extern struct {
    funcs: [*]const u8,
};

const g_h: *HostedConfig = @ptrCast(@alignCast(&c6proto.esp_port.types.g_h));

var s_c6_hosted_tx: [k_c6_hosted_frame_bytes]u8 align(k_c6_hosted_dma_align) = @splat(0);
var s_c6_hosted_rx: [k_c6_hosted_frame_bytes]u8 align(k_c6_hosted_dma_align) = @splat(0);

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

fn c6HostedBuildIdleFrame() void {
    s_c6_hosted_tx[0] = ESP_MAX_IF & 0x0F;
    s_c6_hosted_tx[1] = 0;
    writeLe16(&s_c6_hosted_tx, 2, 0);
    writeLe16(&s_c6_hosted_tx, 4, k_c6_hosted_hdr_bytes);
    writeLe16(&s_c6_hosted_tx, 6, 0);
    writeLe16(&s_c6_hosted_tx, 8, 0);
    s_c6_hosted_tx[10] = 0;
    s_c6_hosted_tx[11] = 0;
    writeLe16(&s_c6_hosted_tx, 6, computeChecksum(&s_c6_hosted_tx, k_c6_hosted_hdr_bytes));
}

fn c6HostedRxFill() Fill {
    var all_zero = true;
    var all_ones = true;
    for (s_c6_hosted_rx) |b| {
        if (b != 0) all_zero = false;
        if (b != k_c6_hosted_byte_ones) all_ones = false;
    }
    if (all_zero) return .zero;
    if (all_ones) return .ones;
    return .mixed;
}

fn c6HostedRxChecksum() u16 {
    const off = readLe16(&s_c6_hosted_rx, 4);
    const len = readLe16(&s_c6_hosted_rx, 2);
    var span: u16 = k_c6_hosted_hdr_bytes;
    if (off == k_c6_hosted_hdr_bytes and len <= k_c6_hosted_max_payload) {
        span +%= len;
    }
    const saved = readLe16(&s_c6_hosted_rx, 6);
    writeLe16(&s_c6_hosted_rx, 6, 0);
    const calc = computeChecksum(&s_c6_hosted_rx, span);
    writeLe16(&s_c6_hosted_rx, 6, saved);
    return calc;
}

fn c6HostedClassify(rc: i32, calc: u16) Verdict {
    const fill = c6HostedRxFill();
    if (rc != RET_OK) return .transfer;
    if (fill == .zero) return .zero;
    if (fill == .ones) return .ones;
    const if_type = s_c6_hosted_rx[0] & 0x0F;
    const if_num = (s_c6_hosted_rx[0] >> 4) & 0x0F;
    const len = readLe16(&s_c6_hosted_rx, 2);
    const off = readLe16(&s_c6_hosted_rx, 4);
    const csum = readLe16(&s_c6_hosted_rx, 6);
    if (if_type == ESP_MAX_IF and if_num == k_c6_hosted_filler_if_num and len == 0) return .idle;
    if (off != k_c6_hosted_hdr_bytes) return .offset;
    if (len > k_c6_hosted_max_payload) return .length;
    if (csum != calc) return .csum;
    return .pass;
}

fn verdictText(v: Verdict) []const u8 {
    return switch (v) {
        .pass => "link up",
        .idle => "link up -- co-processor returned its idle filler frame",
        .transfer => "bus transfer did not return RET_OK",
        .zero => "receive buffer all-zero -- co-processor did not drive the bus",
        .ones => "receive buffer all-ones -- co-processor did not drive the bus",
        .offset => "header offset is not the payload-header size",
        .length => "advertised length exceeds MAX_PAYLOAD_SIZE",
        .csum => "checksum mismatch",
    };
}

fn printRxHeader(calc: u16) void {
    con.c6_hosted_puts("c6_hosted_init: rx if_type=");
    con.c6_hosted_put_u32(s_c6_hosted_rx[0] & 0x0F);
    con.c6_hosted_puts(" if_num=");
    con.c6_hosted_put_u32((s_c6_hosted_rx[0] >> 4) & 0x0F);
    con.c6_hosted_puts(" flags=0x");
    con.c6_hosted_put_hex(s_c6_hosted_rx[1], k_c6_hosted_hex_byte);
    con.c6_hosted_puts(" len=");
    con.c6_hosted_put_u32(readLe16(&s_c6_hosted_rx, 2));
    con.c6_hosted_puts(" offset=");
    con.c6_hosted_put_u32(readLe16(&s_c6_hosted_rx, 4));
    con.c6_hosted_puts(" seq_num=");
    con.c6_hosted_put_u32(readLe16(&s_c6_hosted_rx, 8));
    con.c6_hosted_puts(" csum=0x");
    con.c6_hosted_put_hex(readLe16(&s_c6_hosted_rx, 6), k_c6_hosted_hex_csum);
    con.c6_hosted_puts(" calc=0x");
    con.c6_hosted_put_hex(calc, k_c6_hosted_hex_csum);
    con.c6_hosted_puts("\r\n");
}

pub fn c6_hosted_run_transaction() callconv(.c) void {
    c6HostedBuildIdleFrame();
    var ctx = HostedTransportCtx{
        .tx_buf = &s_c6_hosted_tx,
        .tx_buf_size = k_c6_hosted_frame_bytes,
        .rx_buf = &s_c6_hosted_rx,
    };
    const rc = doBusTransferVtable(&ctx);
    const calc = c6HostedRxChecksum();
    const verdict = c6HostedClassify(rc, calc);

    con.c6_hosted_puts("c6_hosted_init: transfer rc=");
    con.c6_hosted_put_i32(rc);
    con.c6_hosted_puts(" frame_bytes=");
    con.c6_hosted_put_u32(k_c6_hosted_frame_bytes);
    con.c6_hosted_puts("\r\n");
    printRxHeader(calc);
    const ok = (verdict == .pass) or (verdict == .idle);
    con.c6_hosted_puts(if (ok) "c6_hosted_init: PASS " else "c6_hosted_init: FAIL ");
    con.c6_hosted_puts(verdictText(verdict));
    con.c6_hosted_puts("\r\n");
}
