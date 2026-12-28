//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_cache_store paged-read + crash-replay demo for RA8D2.

const std = @import("std");
const cache_store = @import("fw_cache_store");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const csp_nor = @import("csp_nor.zig");

pub const panic = std.debug.no_panic;

const csp_baud: u32 = 115_200;
const csp_index_cap: usize = 8;
const csp_staging_bytes: usize = 512;
const csp_logical_sectors: u32 = 128;
const csp_blob_bytes: usize = 1300;
const csp_small_bytes: usize = 100;
const csp_late_bytes: usize = 300;
const csp_window_bytes: u32 = 16;
const csp_reemit_ms: u32 = 1000;
const csp_radix_dec: u32 = 10;
const csp_u32_buf_size: usize = 12;
const csp_pattern_mul: u32 = 31;
const csp_pattern_add: u32 = 7;
const csp_bad_overprov: u8 = 91;
const csp_tiny_staging: u32 = 64;
const k_ra8_cache_store_sector_bytes: u32 = 512;

const csp_key_big: u32 = 0xC0FF_EE01;
const csp_key_small: u32 = 0xC0FF_EE02;
const csp_key_late: u32 = 0xC0FF_EE03;
const csp_key_missing: u32 = 0xDEAD_BE01;

const csp_stage_none: u8 = 0;
const csp_stage_mount: u8 = 1;
const csp_stage_seed: u8 = 2;
const csp_stage_paged: u8 = 3;
const csp_stage_replay: u8 = 4;
const csp_stage_guards: u8 = 5;
const csp_stage_unwind: u8 = 6;

const k_ra8_ok: i32 = 0;
const k_ra8_err_invalid_arg: i32 = 0x103;
const k_ra8_err_invalid_state: i32 = 0x104;
const k_ra8_err_invalid_size: i32 = 0x105;
const k_ra8_err_not_found: i32 = 0x106;
const k_ra8_err_busy: i32 = 0x109;
const k_ra8_err_exists: i32 = 0x10C;
const k_ra8_err_not_initialized: i32 = 0x10F;
const k_ra8_err_out_of_range: i32 = 0x208;
const k_ra8_err_null_ptr: i32 = 0x504;

// Verified cortex-m85 ABI: @sizeOf(fw_cache_store_t) == 44, inited @ 41.
const Ra8CacheStore = extern struct {
    raw: [44]u8 align(4) = @splat(0),
};
const off_store_inited: usize = 41;

// Verified cortex-m85 ABI: @sizeOf(fw_cache_store_entry_t) == 16.
const Ra8CacheStoreEntry = extern struct {
    raw: [16]u8 align(4),
};

// Verified cortex-m85 ABI: @sizeOf(fw_cache_store_reader_t) == 16, byte_len @ 12.
const Ra8CacheStoreReader = extern struct {
    raw: [16]u8 align(4) = @splat(0),
};
const off_reader_byte_len: usize = 12;

const Ra8CacheStoreCfg = extern struct {
    nor_flash: *csp_nor.LxNorFlash,
    nor_driver_init: *const fn (?*csp_nor.LxNorFlash) callconv(.c) u32,
    name: [*:0]const u8,
    index: [*]Ra8CacheStoreEntry,
    staging: [*]u8,
    staging_bytes: u32,
    logical_sectors: u32,
    index_cap: u16,
    overprovision_pct: u8,
    format: bool,
};

const CspResult = struct {
    stage: u8 = 0,
    status: i32 = k_ra8_ok,
    bytes_verified: u32 = 0,
    recovered: u32 = 0,
    guards_ok: u32 = 0,
};

inline fn fw_cache_store_init(store: anytype, cfg: anytype) u16 {
    const cfg_ptr: ?*const cache_store.Config = switch (@typeInfo(@TypeOf(cfg))) {
        .null => null,
        .optional => if (cfg) |c| @ptrCast(@alignCast(c)) else null,
        else => @ptrCast(@alignCast(cfg)),
    };
    return cache_store.fw_cache_store_init(@ptrCast(@alignCast(store)), cfg_ptr);
}
inline fn fw_cache_store_put(store: anytype, key: u32, data: ?[*]const u8, len: u32) u16 {
    return cache_store.fw_cache_store_put(@ptrCast(@alignCast(store)), key, data, len);
}
inline fn fw_cache_store_get(store: anytype, key: u32, out_reader: anytype) u16 {
    return cache_store.fw_cache_store_get(@ptrCast(@alignCast(store)), key, @ptrCast(@alignCast(out_reader)));
}
inline fn fw_cache_store_read(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) u16 {
    return cache_store.fw_cache_store_read(ctx, offset, buf, len);
}
inline fn fw_cache_store_evict(store: anytype, key: u32) u16 {
    return cache_store.fw_cache_store_evict(@ptrCast(@alignCast(store)), key);
}
inline fn fw_cache_store_pin(store: anytype, key: u32, pin: bool) u16 {
    return cache_store.fw_cache_store_pin(@ptrCast(@alignCast(store)), key, pin);
}
inline fn fw_cache_store_sync(store: anytype) u16 {
    return cache_store.fw_cache_store_sync(@ptrCast(@alignCast(store)));
}
inline fn fw_cache_store_close(store: anytype) u16 {
    return cache_store.fw_cache_store_close(@ptrCast(@alignCast(store)));
}

var nor_a: csp_nor.LxNorFlash = undefined;
var nor_b: csp_nor.LxNorFlash = undefined;
var store_val: Ra8CacheStore = undefined;
var index_val: [csp_index_cap]Ra8CacheStoreEntry = undefined;
var staging_val: [csp_staging_bytes]u8 = undefined;
var blob: [csp_blob_bytes]u8 = undefined;
var read: [csp_blob_bytes]u8 = undefined;
var reader_val: Ra8CacheStoreReader = undefined;

fn readerByteLen(r: *const Ra8CacheStoreReader) u32 {
    const ptr: *const u32 = @ptrCast(@alignCast(&r.raw[off_reader_byte_len]));
    return ptr.*;
}

fn storeInited(s: *const Ra8CacheStore) bool {
    return s.raw[off_store_inited] != 0;
}

fn cspPattern(offset: u32, salt: u32) u8 {
    return @truncate((offset *% csp_pattern_mul) +% csp_pattern_add +% salt);
}

fn cspFill(buf: []u8, base: u32, salt: u32) void {
    for (buf, 0..) |*b, i| {
        b.* = cspPattern(base +% @as(u32, @intCast(i)), salt);
    }
}

fn cspCheck(buf: []const u8, base: u32, salt: u32) bool {
    for (buf, 0..) |b, i| {
        if (b != cspPattern(base +% @as(u32, @intCast(i)), salt)) return false;
    }
    return true;
}

fn cspExpect(got: i32, want: i32, counter: *u32) i32 {
    if (got != want) return k_ra8_err_invalid_state;
    counter.* += 1;
    return k_ra8_ok;
}

fn cspCfg(nor: *csp_nor.LxNorFlash, format: bool) Ra8CacheStoreCfg {
    return .{
        .nor_flash = nor,
        .nor_driver_init = csp_nor.csp_nor_init,
        .name = "ra8_cache_paged",
        .index = &index_val,
        .staging = &staging_val,
        .staging_bytes = staging_val.len,
        .logical_sectors = csp_logical_sectors,
        .index_cap = csp_index_cap,
        .overprovision_pct = 0,
        .format = format,
    };
}

fn cspLegMount() i32 {
    csp_nor.csp_nor_wipe();
    @memset(&store_val.raw, 0);
    const cf = cspCfg(&nor_a, true);
    const rc = fw_cache_store_init(&store_val, &cf);
    if (rc != k_ra8_ok) return rc;
    if (!storeInited(&store_val)) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn cspLegSeed(res: *CspResult) i32 {
    _ = res;
    cspFill(&blob, 0, csp_key_big);
    var rc = fw_cache_store_put(&store_val, csp_key_big, &blob, csp_blob_bytes);
    if (rc != k_ra8_ok) return rc;

    cspFill(blob[0..csp_small_bytes], 0, csp_key_small);
    rc = fw_cache_store_put(&store_val, csp_key_small, &blob, csp_small_bytes);
    if (rc != k_ra8_ok) return rc;

    cspFill(&blob, 0, csp_key_big);
    rc = fw_cache_store_get(&store_val, csp_key_big, &reader_val);
    if (rc != k_ra8_ok) return rc;
    if (readerByteLen(&reader_val) != csp_blob_bytes) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn cspWindow(offset: u32, len: u32, res: *CspResult) i32 {
    const rc = fw_cache_store_read(&reader_val, offset, &read, len);
    if (rc != k_ra8_ok) return rc;
    if (!cspCheck(read[0..len], offset, csp_key_big)) return k_ra8_err_invalid_state;
    res.bytes_verified += len;
    return k_ra8_ok;
}

fn cspLegPaged(res: *CspResult) i32 {
    const sector = k_ra8_cache_store_sector_bytes;
    const win = csp_window_bytes;
    const total: u32 = csp_blob_bytes;
    const windows = [_][2]u32{
        .{ 0, total },
        .{ 0, win },
        .{ sector - (win / 2), win },
        .{ (2 * sector) - 3, win },
        .{ total - 5, 5 },
    };
    for (windows) |w| {
        const rc = cspWindow(w[0], w[1], res);
        if (rc != k_ra8_ok) return rc;
    }
    var rc = cspExpect(fw_cache_store_read(&reader_val, total - 2, &read, 4), k_ra8_err_out_of_range, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_read(null, 0, &read, 4), k_ra8_err_null_ptr, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    return cspExpect(fw_cache_store_read(&reader_val, 0, null, 4), k_ra8_err_null_ptr, &res.guards_ok);
}

fn cspRecover(key: u32, want_len: u32, reader: *Ra8CacheStoreReader, res: *CspResult) u16 {
    const rc = fw_cache_store_get(&store_val, key, reader);
    if (rc != k_ra8_ok) return rc;
    if (readerByteLen(reader) != want_len) return k_ra8_err_invalid_state;
    res.recovered += 1;
    return k_ra8_ok;
}

fn cspLegReplay(res: *CspResult) i32 {
    var rc = fw_cache_store_sync(&store_val);
    if (rc != k_ra8_ok) return rc;
    cspFill(blob[0..csp_late_bytes], 0, csp_key_late);
    rc = fw_cache_store_put(&store_val, csp_key_late, &blob, csp_late_bytes);
    if (rc != k_ra8_ok) return rc;

    @memset(&nor_b.raw, 0);
    @memset(&store_val.raw, 0);
    const cf = cspCfg(&nor_b, false);
    rc = fw_cache_store_init(&store_val, &cf);
    if (rc != k_ra8_ok) return rc;

    var late: Ra8CacheStoreReader = .{};
    var small: Ra8CacheStoreReader = .{};
    rc = cspRecover(csp_key_late, csp_late_bytes, &late, res);
    if (rc != k_ra8_ok) return rc;
    rc = fw_cache_store_read(&late, 0, &read, csp_late_bytes);
    if (rc != k_ra8_ok) return rc;
    if (!cspCheck(read[0..csp_late_bytes], 0, csp_key_late)) return k_ra8_err_invalid_state;
    res.bytes_verified += csp_late_bytes;

    rc = cspRecover(csp_key_small, csp_small_bytes, &small, res);
    if (rc != k_ra8_ok) return rc;
    rc = cspRecover(csp_key_big, csp_blob_bytes, &reader_val, res);
    if (rc != k_ra8_ok) return rc;
    return cspWindow(k_ra8_cache_store_sector_bytes - 4, 8, res);
}

fn cspLegGuards(res: *CspResult) i32 {
    var probe: Ra8CacheStoreReader = .{};
    var rc = cspExpect(fw_cache_store_put(&store_val, csp_key_big, &blob, csp_small_bytes), k_ra8_err_exists, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_put(&store_val, csp_key_missing, &blob, 0), k_ra8_err_invalid_size, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_put(&store_val, csp_key_missing, null, 4), k_ra8_err_null_ptr, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_get(&store_val, csp_key_missing, &probe), k_ra8_err_not_found, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_evict(&store_val, csp_key_missing), k_ra8_err_not_found, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;

    rc = fw_cache_store_pin(&store_val, csp_key_small, true);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_evict(&store_val, csp_key_small), k_ra8_err_busy, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = fw_cache_store_pin(&store_val, csp_key_small, false);
    if (rc != k_ra8_ok) return rc;
    rc = fw_cache_store_evict(&store_val, csp_key_small);
    if (rc != k_ra8_ok) return rc;
    return cspExpect(fw_cache_store_get(&store_val, csp_key_small, &probe), k_ra8_err_not_found, &res.guards_ok);
}

fn cspPostClose(res: *CspResult) i32 {
    var probe: Ra8CacheStoreReader = .{};
    var rc = cspExpect(fw_cache_store_put(&store_val, csp_key_missing, &blob, 4), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_get(&store_val, csp_key_big, &probe), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_evict(&store_val, csp_key_big), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_pin(&store_val, csp_key_big, true), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_sync(&store_val), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    return cspExpect(fw_cache_store_close(&store_val), k_ra8_err_not_initialized, &res.guards_ok);
}

fn cspInitRejects(res: *CspResult) i32 {
    var spare: Ra8CacheStore = .{};
    var bad = cspCfg(&nor_b, false);
    var rc = cspExpect(fw_cache_store_init(&spare, null), k_ra8_err_null_ptr, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    bad.staging_bytes = csp_tiny_staging;
    rc = cspExpect(fw_cache_store_init(&spare, &bad), k_ra8_err_invalid_size, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    bad.staging_bytes = staging_val.len;
    bad.overprovision_pct = csp_bad_overprov;
    return cspExpect(fw_cache_store_init(&spare, &bad), k_ra8_err_invalid_arg, &res.guards_ok);
}

fn cspLegUnwind(res: *CspResult) i32 {
    const rc = fw_cache_store_close(&store_val);
    if (rc != k_ra8_ok) return rc;
    if (storeInited(&store_val)) return k_ra8_err_invalid_state;
    const closed = cspPostClose(res);
    if (closed != k_ra8_ok) return closed;
    return cspInitRejects(res);
}

fn cspRun(res: *CspResult) i32 {
    res.stage = csp_stage_mount;
    var rc = cspLegMount();
    if (rc == k_ra8_ok) {
        res.stage = csp_stage_seed;
        rc = cspLegSeed(res);
    }
    if (rc == k_ra8_ok) {
        res.stage = csp_stage_paged;
        rc = cspLegPaged(res);
    }
    if (rc == k_ra8_ok) {
        res.stage = csp_stage_replay;
        rc = cspLegReplay(res);
    }
    if (rc == k_ra8_ok) {
        res.stage = csp_stage_guards;
        rc = cspLegGuards(res);
    }
    if (rc == k_ra8_ok) {
        res.stage = csp_stage_unwind;
        rc = cspLegUnwind(res);
    }
    res.status = rc;
    if (rc == k_ra8_ok) res.stage = csp_stage_none;
    return rc;
}

fn cspPanicHalt() noreturn {
    _ = board.console.flush();
    while (true) asm volatile ("wfi");
}

fn cspSetupOrHalt() void {
    const cfg: board.bringup.Cfg = .{ .console_baud = csp_baud };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) cspPanicHalt();
}

fn cspPrint(s: []const u8) void {
    _ = board.console.write(s);
}

fn cspPrintU32(value_in: u32) void {
    var buf: [csp_u32_buf_size]u8 = undefined;
    var i: usize = buf.len;
    var value = value_in;
    if (value == 0) {
        i -= 1;
        buf[i] = '0';
    } else {
        while (value != 0 and i > 0) {
            i -= 1;
            buf[i] = @intCast('0' + (value % csp_radix_dec));
            value /= csp_radix_dec;
        }
    }
    cspPrint(buf[i..]);
}

fn cspReport(res: *const CspResult) void {
    if (res.status == k_ra8_ok) {
        cspPrint("[csp] cache_store paged demo PASS bytes=");
        cspPrintU32(res.bytes_verified);
        cspPrint(" recovered=");
        cspPrintU32(res.recovered);
        cspPrint(" guards=");
        cspPrintU32(res.guards_ok);
        cspPrint("\r\n");
        return;
    }
    cspPrint("[csp] cache_store paged demo FAIL stage=");
    cspPrintU32(res.stage);
    cspPrint(" status=");
    cspPrintU32(@bitCast(res.status));
    cspPrint("\r\n");
}

pub fn main() void {
    cspSetupOrHalt();
    hal.isr.enableGlobals();
    cspPrint("[csp] cache_store paged demo: formatting RAM-backed LevelX...\r\n");
    var res = CspResult{};
    _ = cspRun(&res);
    cspReport(&res);
    while (true) {
        core.time.delayMs(csp_reemit_ms);
        cspReport(&res);
    }
}
