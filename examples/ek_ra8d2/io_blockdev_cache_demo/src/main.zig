// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! ra8_io caching block device contract demo.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const io = @import("ra8_io");

const k_demo_uart_baud: u32 = 115200;
const k_demo_disk_blocks: u32 = 64;
const k_demo_cache_slots: u32 = 4;
const k_demo_span_blocks: u32 = 3;
const k_demo_legs: u32 = 7;
const k_demo_seed_mul: u32 = 31;
const k_demo_seed_add: u32 = 7;
const k_demo_payload_mul: u32 = 13;
const k_demo_payload_add: u32 = 3;
const k_demo_lru_expect_h: u32 = 4;
const k_demo_lru_expect_m: u32 = 6;

const k_demo_lba_probe: u32 = 0;
const k_demo_lba_write: u32 = 5;
const k_demo_lba_lru_a: u32 = 10;
const k_demo_lba_lru_b: u32 = 11;
const k_demo_lba_lru_c: u32 = 12;
const k_demo_lba_lru_d: u32 = 13;
const k_demo_lba_lru_e: u32 = 14;
const k_demo_lba_erase: u32 = 20;
const k_demo_lba_keep: u32 = 22;
const k_demo_lba_span: u32 = 30;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 260;
const k_ra8_err_invalid_size: u16 = 261;
const k_ra8_err_checksum_mismatch: u16 = 1282;
const k_ra8_err_null_ptr: u16 = 1284;
const k_ra8_io_block_size_bytes: usize = 512;
const k_ra8_io_erase_value_zero: u8 = 0;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const IoStream = io.Stream;

const IoBlockdev = io.Blockdev;

const IoBlockdevRamState = io.BlockdevRamState;

const IoBlockdevCacheSlot = extern struct {
    lba: u32 = 0,
    last_use: u32 = 0,
    valid: bool = false,
};

const IoBlockdevCacheState = extern struct {
    under: ?*const IoBlockdev = null,
    data: ?[*]u8 = null,
    slots: ?[*]IoBlockdevCacheSlot = null,
    n_slots: u32 = 0,
    clock: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
};

const IoBlockdevCaps = io.BlockdevCaps;

var s_disk: [k_demo_disk_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_under: IoBlockdev = .{ .iface = null, .ctx = null };
var s_ustate: IoBlockdevRamState = .{};
var s_cached: IoBlockdev = .{ .iface = null, .ctx = null };
var s_cstate: IoBlockdevCacheState = .{};
var s_cache_data: [k_demo_cache_slots * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_cache_slots: [k_demo_cache_slots]IoBlockdevCacheSlot = @splat(.{});
var s_blk: [k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_pay: [k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_span: [k_demo_span_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_uart: IoStream = .{ .iface = null, .ctx = null };

fn demoPrint(msg: [:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(&s_uart, msg.ptr);
}

fn demoSetupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_demo_uart_baud };
    var bringup_out = BringupOut{};
    if ((board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) or
        (board.console_stream.open(@ptrCast(&s_uart)) != k_ra8_ok))
    {
        while (true) {}
    }
}

fn demoPattern(lba: u32, off: u32) u8 {
    return @truncate((lba *% k_demo_seed_mul) +% off +% k_demo_seed_add);
}

fn demoSeedDisk() void {
    for (0..k_demo_disk_blocks) |lba_u| {
        const lba: u32 = @intCast(lba_u);
        for (0..k_ra8_io_block_size_bytes) |off| {
            s_disk[(lba_u * k_ra8_io_block_size_bytes) + off] = demoPattern(lba, @intCast(off));
        }
    }
}

fn demoExpectPattern(buf: [*]const u8, lba: u32, count: u32) u16 {
    for (0..count) |i| {
        for (0..k_ra8_io_block_size_bytes) |off| {
            const at = (i * k_ra8_io_block_size_bytes) + off;
            if (buf[at] != demoPattern(lba + @as(u32, @intCast(i)), @intCast(off))) {
                return k_ra8_err_checksum_mismatch;
            }
        }
    }
    return k_ra8_ok;
}

fn demoRebindCache() u16 {
    s_cached = .{ .iface = null, .ctx = null };
    s_cstate = .{};
    s_cache_slots = @splat(.{});
    return io.abi.ra8_io_blockdev_cache_init(
        &s_cached,
        &s_cstate,
        &s_under,
        &s_cache_data,
        &s_cache_slots,
        k_demo_cache_slots,
    );
}

fn demoExpectStats(hits: u32, misses: u32) u16 {
    var h: u32 = 0;
    var m: u32 = 0;
    const err = io.abi.ra8_io_blockdev_cache_stats(&s_cstate, &h, &m);
    if (err != k_ra8_ok) return err;
    if (h != hits or m != misses) return k_ra8_err_checksum_mismatch;
    return k_ra8_ok;
}

fn demoLegBind() u16 {
    var err = demoRebindCache();
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(0, 0);
    if (err != k_ra8_ok) return err;

    var want = IoBlockdevCaps{};
    var got = IoBlockdevCaps{};
    err = io.abi.ra8_io_blockdev_get_caps(&s_under, &want);
    if (err != k_ra8_ok) return err;
    err = io.abi.ra8_io_blockdev_get_caps(&s_cached, &got);
    if (err != k_ra8_ok) return err;
    if (got.block_count != want.block_count or
        got.erase_unit_blocks != want.erase_unit_blocks or
        got.program_size_bytes != want.program_size_bytes or
        got.logical_block_bytes != want.logical_block_bytes or
        got.erase_value != want.erase_value or
        got.must_erase_before_write != want.must_erase_before_write or
        got.read_only != want.read_only)
    {
        return k_ra8_err_checksum_mismatch;
    }
    return k_ra8_ok;
}

fn demoLegHitmiss() u16 {
    var err = demoRebindCache();
    if (err != k_ra8_ok) return err;
    err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_probe, 1, &s_blk);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_blk, k_demo_lba_probe, 1);
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(0, 1);
    if (err != k_ra8_ok) return err;

    s_blk = @splat(0);
    err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_probe, 1, &s_blk);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_blk, k_demo_lba_probe, 1);
    if (err != k_ra8_ok) return err;
    return demoExpectStats(1, 1);
}

fn demoLegWritethrough() u16 {
    var err = demoRebindCache();
    if (err != k_ra8_ok) return err;
    for (0..k_ra8_io_block_size_bytes) |off| {
        s_pay[off] = @truncate((@as(u32, @intCast(off)) *% k_demo_payload_mul) +% k_demo_payload_add);
    }
    err = io.abi.ra8_io_blockdev_write(&s_cached, k_demo_lba_write, 1, &s_pay);
    if (err != k_ra8_ok) return err;

    const at = k_demo_lba_write * k_ra8_io_block_size_bytes;
    if (!bytesEqual(s_disk[at..][0..k_ra8_io_block_size_bytes], &s_pay)) {
        return k_ra8_err_checksum_mismatch;
    }

    err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_write, 1, &s_blk);
    if (err != k_ra8_ok) return err;
    if (!bytesEqual(&s_blk, &s_pay)) return k_ra8_err_checksum_mismatch;
    return demoExpectStats(1, 0);
}

fn demoLegLru() u16 {
    const k_fill = [_]u32{ k_demo_lba_lru_a, k_demo_lba_lru_b, k_demo_lba_lru_c, k_demo_lba_lru_d };
    const k_after = [_]u32{
        k_demo_lba_lru_a, k_demo_lba_lru_e, k_demo_lba_lru_c,
        k_demo_lba_lru_d, k_demo_lba_lru_a, k_demo_lba_lru_b,
    };

    var err = demoRebindCache();
    if (err != k_ra8_ok) return err;
    for (k_fill) |lba| {
        err = io.abi.ra8_io_blockdev_read(&s_cached, lba, 1, &s_blk);
        if (err != k_ra8_ok) return err;
        err = demoExpectPattern(&s_blk, lba, 1);
        if (err != k_ra8_ok) return err;
    }
    err = demoExpectStats(0, k_demo_cache_slots);
    if (err != k_ra8_ok) return err;

    for (k_after) |lba| {
        err = io.abi.ra8_io_blockdev_read(&s_cached, lba, 1, &s_blk);
        if (err != k_ra8_ok) return err;
        err = demoExpectPattern(&s_blk, lba, 1);
        if (err != k_ra8_ok) return err;
    }
    return demoExpectStats(k_demo_lru_expect_h, k_demo_lru_expect_m);
}

fn demoLegErase() u16 {
    const erase_count: u32 = 2;
    var err = demoRebindCache();
    if (err != k_ra8_ok) return err;
    err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_erase, erase_count, &s_span);
    if (err != k_ra8_ok) return err;
    err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_keep, 1, &s_blk);
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(0, 3);
    if (err != k_ra8_ok) return err;

    err = io.abi.ra8_io_blockdev_erase(&s_cached, k_demo_lba_erase, erase_count);
    if (err != k_ra8_ok) return err;

    err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_keep, 1, &s_blk);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_blk, k_demo_lba_keep, 1);
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(1, 3);
    if (err != k_ra8_ok) return err;

    for (0..erase_count) |i| {
        err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_erase + @as(u32, @intCast(i)), 1, &s_blk);
        if (err != k_ra8_ok) return err;
        for (s_blk) |b| {
            if (b != k_ra8_io_erase_value_zero) return k_ra8_err_checksum_mismatch;
        }
    }
    return demoExpectStats(1, 3 + erase_count);
}

fn demoLegSpan() u16 {
    const n = k_demo_span_blocks;
    var err = demoRebindCache();
    if (err != k_ra8_ok) return err;
    err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_span, n, &s_span);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_span, k_demo_lba_span, n);
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(0, n);
    if (err != k_ra8_ok) return err;

    s_span = @splat(0);
    err = io.abi.ra8_io_blockdev_read(&s_cached, k_demo_lba_span, n, &s_span);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_span, k_demo_lba_span, n);
    if (err != k_ra8_ok) return err;
    return demoExpectStats(n, n);
}

fn demoLegGuards() u16 {
    var bd: IoBlockdev = .{ .iface = null, .ctx = null };
    var st = IoBlockdevCacheState{};
    const slots = k_demo_cache_slots;

    if (io.abi.ra8_io_blockdev_cache_init(null, &st, &s_under, &s_cache_data, &s_cache_slots, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (io.abi.ra8_io_blockdev_cache_init(&bd, null, &s_under, &s_cache_data, &s_cache_slots, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (io.abi.ra8_io_blockdev_cache_init(&bd, &st, null, &s_cache_data, &s_cache_slots, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (io.abi.ra8_io_blockdev_cache_init(&bd, &st, &s_under, null, &s_cache_slots, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (io.abi.ra8_io_blockdev_cache_init(&bd, &st, &s_under, &s_cache_data, null, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (io.abi.ra8_io_blockdev_cache_init(&bd, &st, &s_under, &s_cache_data, &s_cache_slots, 0) != k_ra8_err_invalid_size) {
        return k_ra8_err_invalid_state;
    }
    if (bd.iface != null) return k_ra8_err_invalid_state;

    var h: u32 = 0;
    if (io.abi.ra8_io_blockdev_cache_stats(null, &h, null) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    const err = demoRebindCache();
    if (err != k_ra8_ok) return err;
    return io.abi.ra8_io_blockdev_cache_stats(&s_cstate, null, null);
}

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (x != y) return false;
    }
    return true;
}

fn demoRun(out_hits: *u32, out_misses: *u32) u16 {
    demoSeedDisk();
    var err = io.abi.ra8_io_blockdev_ram_init(&s_under, &s_ustate, &s_disk, k_demo_disk_blocks, false);
    if (err != k_ra8_ok) return err;
    err = demoLegBind();
    if (err != k_ra8_ok) return err;
    err = demoLegHitmiss();
    if (err != k_ra8_ok) return err;
    err = demoLegWritethrough();
    if (err != k_ra8_ok) return err;
    err = demoLegLru();
    if (err != k_ra8_ok) return err;
    err = demoLegErase();
    if (err != k_ra8_ok) return err;
    err = demoLegSpan();
    if (err != k_ra8_ok) return err;
    err = demoLegGuards();
    if (err != k_ra8_ok) return err;
    return io.abi.ra8_io_blockdev_cache_stats(&s_cstate, out_hits, out_misses);
}

pub fn main() void {
    core.log.init();
    demoSetupOrHalt();
    _ = io.abi.ra8_io_log_attach(&s_uart);
    demoPrint("io_blockdev_cache_demo: boot\r\n");

    var hits: u32 = 0;
    var misses: u32 = 0;
    const e = demoRun(&hits, &misses);
    if (e == k_ra8_ok) {
        demoPrint("io_blockdev_cache_demo: legs=");
        _ = io.abi.ra8_io_stream_put_u32(&s_uart, k_demo_legs);
        demoPrint(" hits=");
        _ = io.abi.ra8_io_stream_put_u32(&s_uart, hits);
        demoPrint(" misses=");
        _ = io.abi.ra8_io_stream_put_u32(&s_uart, misses);
        demoPrint(" PASS\r\n");
    } else {
        demoPrint("io_blockdev_cache_demo: err=");
        _ = io.abi.ra8_io_stream_put_u32(&s_uart, e);
        demoPrint(" FAIL\r\n");
    }
    _ = board.console.flush();
    while (true) {}
}
