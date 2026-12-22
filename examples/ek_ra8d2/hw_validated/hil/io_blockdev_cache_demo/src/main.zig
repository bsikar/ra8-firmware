// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! ra8_io caching block device contract demo.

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

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const IoStream = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const IoBlockdev = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const IoBlockdevRamState = extern struct {
    storage: ?[*]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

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

const IoBlockdevCaps = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

extern fn ra8_log_init() callconv(.c) void;
inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_console_stream(out: *IoStream) u16 {
    const Abi = struct {
        extern fn ra8_board_console_stream(out: *IoStream) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_console_stream(out));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_io_log_attach(s: *IoStream) callconv(.c) u16;
extern fn ra8_io_stream_puts(s: *IoStream, str: [*:0]const u8) callconv(.c) u16;
extern fn ra8_io_stream_put_u32(s: *IoStream, value: u32) callconv(.c) u16;
extern fn ra8_io_blockdev_ram_init(bd: *IoBlockdev, state: *IoBlockdevRamState, storage: [*]u8, block_count: u32, read_only: bool) callconv(.c) u16;
extern fn ra8_io_blockdev_cache_init(
    bd: ?*IoBlockdev,
    state: ?*IoBlockdevCacheState,
    under: ?*const IoBlockdev,
    data: ?[*]u8,
    slots: ?[*]IoBlockdevCacheSlot,
    n_slots: u32,
) callconv(.c) u16;
extern fn ra8_io_blockdev_cache_stats(state: ?*const IoBlockdevCacheState, out_hits: ?*u32, out_misses: ?*u32) callconv(.c) u16;
extern fn ra8_io_blockdev_read(bd: *const IoBlockdev, lba: u32, count: u32, buf: [*]u8) callconv(.c) u16;
extern fn ra8_io_blockdev_write(bd: *const IoBlockdev, lba: u32, count: u32, buf: [*]const u8) callconv(.c) u16;
extern fn ra8_io_blockdev_erase(bd: *const IoBlockdev, lba: u32, count: u32) callconv(.c) u16;
extern fn ra8_io_blockdev_get_caps(bd: *const IoBlockdev, out: *IoBlockdevCaps) callconv(.c) u16;

var s_disk: [k_demo_disk_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_under: IoBlockdev = .{};
var s_ustate: IoBlockdevRamState = .{};
var s_cached: IoBlockdev = .{};
var s_cstate: IoBlockdevCacheState = .{};
var s_cache_data: [k_demo_cache_slots * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_cache_slots: [k_demo_cache_slots]IoBlockdevCacheSlot = @splat(.{});
var s_blk: [k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_pay: [k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_span: [k_demo_span_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_uart: IoStream = .{};

fn demoPrint(msg: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, msg);
}

fn demoSetupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_demo_uart_baud };
    var bringup_out = BringupOut{};
    if ((ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) or
        (ra8_board_console_stream(&s_uart) != k_ra8_ok))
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
    s_cached = .{};
    s_cstate = .{};
    s_cache_slots = @splat(.{});
    return ra8_io_blockdev_cache_init(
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
    const err = ra8_io_blockdev_cache_stats(&s_cstate, &h, &m);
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
    err = ra8_io_blockdev_get_caps(&s_under, &want);
    if (err != k_ra8_ok) return err;
    err = ra8_io_blockdev_get_caps(&s_cached, &got);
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
    err = ra8_io_blockdev_read(&s_cached, k_demo_lba_probe, 1, &s_blk);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_blk, k_demo_lba_probe, 1);
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(0, 1);
    if (err != k_ra8_ok) return err;

    s_blk = @splat(0);
    err = ra8_io_blockdev_read(&s_cached, k_demo_lba_probe, 1, &s_blk);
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
    err = ra8_io_blockdev_write(&s_cached, k_demo_lba_write, 1, &s_pay);
    if (err != k_ra8_ok) return err;

    const at = k_demo_lba_write * k_ra8_io_block_size_bytes;
    if (!bytesEqual(s_disk[at..][0..k_ra8_io_block_size_bytes], &s_pay)) {
        return k_ra8_err_checksum_mismatch;
    }

    err = ra8_io_blockdev_read(&s_cached, k_demo_lba_write, 1, &s_blk);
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
        err = ra8_io_blockdev_read(&s_cached, lba, 1, &s_blk);
        if (err != k_ra8_ok) return err;
        err = demoExpectPattern(&s_blk, lba, 1);
        if (err != k_ra8_ok) return err;
    }
    err = demoExpectStats(0, k_demo_cache_slots);
    if (err != k_ra8_ok) return err;

    for (k_after) |lba| {
        err = ra8_io_blockdev_read(&s_cached, lba, 1, &s_blk);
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
    err = ra8_io_blockdev_read(&s_cached, k_demo_lba_erase, erase_count, &s_span);
    if (err != k_ra8_ok) return err;
    err = ra8_io_blockdev_read(&s_cached, k_demo_lba_keep, 1, &s_blk);
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(0, 3);
    if (err != k_ra8_ok) return err;

    err = ra8_io_blockdev_erase(&s_cached, k_demo_lba_erase, erase_count);
    if (err != k_ra8_ok) return err;

    err = ra8_io_blockdev_read(&s_cached, k_demo_lba_keep, 1, &s_blk);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_blk, k_demo_lba_keep, 1);
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(1, 3);
    if (err != k_ra8_ok) return err;

    for (0..erase_count) |i| {
        err = ra8_io_blockdev_read(&s_cached, k_demo_lba_erase + @as(u32, @intCast(i)), 1, &s_blk);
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
    err = ra8_io_blockdev_read(&s_cached, k_demo_lba_span, n, &s_span);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_span, k_demo_lba_span, n);
    if (err != k_ra8_ok) return err;
    err = demoExpectStats(0, n);
    if (err != k_ra8_ok) return err;

    s_span = @splat(0);
    err = ra8_io_blockdev_read(&s_cached, k_demo_lba_span, n, &s_span);
    if (err != k_ra8_ok) return err;
    err = demoExpectPattern(&s_span, k_demo_lba_span, n);
    if (err != k_ra8_ok) return err;
    return demoExpectStats(n, n);
}

fn demoLegGuards() u16 {
    var bd = IoBlockdev{};
    var st = IoBlockdevCacheState{};
    const slots = k_demo_cache_slots;

    if (ra8_io_blockdev_cache_init(null, &st, &s_under, &s_cache_data, &s_cache_slots, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (ra8_io_blockdev_cache_init(&bd, null, &s_under, &s_cache_data, &s_cache_slots, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (ra8_io_blockdev_cache_init(&bd, &st, null, &s_cache_data, &s_cache_slots, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (ra8_io_blockdev_cache_init(&bd, &st, &s_under, null, &s_cache_slots, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (ra8_io_blockdev_cache_init(&bd, &st, &s_under, &s_cache_data, null, slots) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    if (ra8_io_blockdev_cache_init(&bd, &st, &s_under, &s_cache_data, &s_cache_slots, 0) != k_ra8_err_invalid_size) {
        return k_ra8_err_invalid_state;
    }
    if (bd.iface != null) return k_ra8_err_invalid_state;

    var h: u32 = 0;
    if (ra8_io_blockdev_cache_stats(null, &h, null) != k_ra8_err_null_ptr) {
        return k_ra8_err_invalid_state;
    }
    const err = demoRebindCache();
    if (err != k_ra8_ok) return err;
    return ra8_io_blockdev_cache_stats(&s_cstate, null, null);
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
    var err = ra8_io_blockdev_ram_init(&s_under, &s_ustate, &s_disk, k_demo_disk_blocks, false);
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
    return ra8_io_blockdev_cache_stats(&s_cstate, out_hits, out_misses);
}

pub fn main() void {
    ra8_log_init();
    demoSetupOrHalt();
    _ = ra8_io_log_attach(&s_uart);
    demoPrint("io_blockdev_cache_demo: boot\r\n");

    var hits: u32 = 0;
    var misses: u32 = 0;
    const e = demoRun(&hits, &misses);
    if (e == k_ra8_ok) {
        demoPrint("io_blockdev_cache_demo: legs=");
        _ = ra8_io_stream_put_u32(&s_uart, k_demo_legs);
        demoPrint(" hits=");
        _ = ra8_io_stream_put_u32(&s_uart, hits);
        demoPrint(" misses=");
        _ = ra8_io_stream_put_u32(&s_uart, misses);
        demoPrint(" PASS\r\n");
    } else {
        demoPrint("io_blockdev_cache_demo: err=");
        _ = ra8_io_stream_put_u32(&s_uart, e);
        demoPrint(" FAIL\r\n");
    }
    _ = ra8_board_uart_console_flush();
    while (true) {}
}
