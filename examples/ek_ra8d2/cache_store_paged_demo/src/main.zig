//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_cache_store paged-read + crash-replay demo for RA8D2.

const std = @import("std");
const cache_store = @import("fw_cache_store");
const wl_nor = @import("ra8_wear_level_nor");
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
const ra8_cache_store_sector_bytes: u32 = 512;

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

const ok: i32 = 0;
const invalid_arg: i32 = 0x103;
const invalid_state: i32 = 0x104;
const invalid_size: i32 = 0x105;
const not_found: i32 = 0x106;
const busy: i32 = 0x109;
const exists: i32 = 0x10C;
const not_initialized: i32 = 0x10F;
const out_of_range: i32 = 0x208;
const null_ptr: i32 = 0x504;

const CspResult = struct {
    stage: u8 = 0,
    status: i32 = ok,
    bytes_verified: u32 = 0,
    recovered: u32 = 0,
    guards_ok: u32 = 0,
};

var nor_a: wl_nor.NorPartition = .{};
var nor_b: wl_nor.NorPartition = .{};
var store_val: cache_store.Store = .{};
var index_val: [csp_index_cap]cache_store.Entry = @splat(.{});
var staging_val: [csp_staging_bytes]u8 = @splat(0);
var blob: [csp_blob_bytes]u8 = undefined;
var read: [csp_blob_bytes]u8 = undefined;
var reader_val: cache_store.Reader = .{};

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
    if (got != want) return invalid_state;
    counter.* += 1;
    return ok;
}

fn cspCfg(nor: *wl_nor.NorPartition, format: bool) cache_store.Config {
    return .{
        .nor_flash = @ptrCast(nor),
        .nor_driver_init = @ptrCast(&csp_nor.init),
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
    csp_nor.wipe();
    store_val = .{};
    const cf = cspCfg(&nor_a, true);
    const rc = cache_store.fw_cache_store_init(&store_val, &cf);
    if (rc != ok) return rc;
    if (!store_val.inited) return invalid_state;
    return ok;
}

fn cspLegSeed(res: *CspResult) i32 {
    _ = res;
    cspFill(&blob, 0, csp_key_big);
    var rc = cache_store.fw_cache_store_put(&store_val, csp_key_big, &blob, csp_blob_bytes);
    if (rc != ok) return rc;

    cspFill(blob[0..csp_small_bytes], 0, csp_key_small);
    rc = cache_store.fw_cache_store_put(&store_val, csp_key_small, &blob, csp_small_bytes);
    if (rc != ok) return rc;

    cspFill(&blob, 0, csp_key_big);
    rc = cache_store.fw_cache_store_get(&store_val, csp_key_big, &reader_val);
    if (rc != ok) return rc;
    if (reader_val.byte_len != csp_blob_bytes) return invalid_state;
    return ok;
}

fn cspWindow(offset: u32, len: u32, res: *CspResult) i32 {
    const rc = cache_store.fw_cache_store_read(&reader_val, offset, &read, len);
    if (rc != ok) return rc;
    if (!cspCheck(read[0..len], offset, csp_key_big)) return invalid_state;
    res.bytes_verified += len;
    return ok;
}

fn cspLegPaged(res: *CspResult) i32 {
    const sector = ra8_cache_store_sector_bytes;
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
        if (rc != ok) return rc;
    }
    var rc = cspExpect(cache_store.fw_cache_store_read(&reader_val, total - 2, &read, 4), out_of_range, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_read(null, 0, &read, 4), null_ptr, &res.guards_ok);
    if (rc != ok) return rc;
    return cspExpect(cache_store.fw_cache_store_read(&reader_val, 0, null, 4), null_ptr, &res.guards_ok);
}

fn cspRecover(key: u32, want_len: u32, reader: *cache_store.Reader, res: *CspResult) u16 {
    const rc = cache_store.fw_cache_store_get(&store_val, key, reader);
    if (rc != ok) return rc;
    if (reader.byte_len != want_len) return invalid_state;
    res.recovered += 1;
    return ok;
}

fn cspLegReplay(res: *CspResult) i32 {
    var rc = cache_store.fw_cache_store_sync(&store_val);
    if (rc != ok) return rc;
    cspFill(blob[0..csp_late_bytes], 0, csp_key_late);
    rc = cache_store.fw_cache_store_put(&store_val, csp_key_late, &blob, csp_late_bytes);
    if (rc != ok) return rc;

    nor_b.opened = false;
    store_val = .{};
    const cf = cspCfg(&nor_b, false);
    rc = cache_store.fw_cache_store_init(&store_val, &cf);
    if (rc != ok) return rc;

    var late: cache_store.Reader = .{};
    var small: cache_store.Reader = .{};
    rc = cspRecover(csp_key_late, csp_late_bytes, &late, res);
    if (rc != ok) return rc;
    rc = cache_store.fw_cache_store_read(&late, 0, &read, csp_late_bytes);
    if (rc != ok) return rc;
    if (!cspCheck(read[0..csp_late_bytes], 0, csp_key_late)) return invalid_state;
    res.bytes_verified += csp_late_bytes;

    rc = cspRecover(csp_key_small, csp_small_bytes, &small, res);
    if (rc != ok) return rc;
    rc = cspRecover(csp_key_big, csp_blob_bytes, &reader_val, res);
    if (rc != ok) return rc;
    return cspWindow(ra8_cache_store_sector_bytes - 4, 8, res);
}

fn cspLegGuards(res: *CspResult) i32 {
    var probe: cache_store.Reader = .{};
    var rc = cspExpect(cache_store.fw_cache_store_put(&store_val, csp_key_big, &blob, csp_small_bytes), exists, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_put(&store_val, csp_key_missing, &blob, 0), invalid_size, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_put(&store_val, csp_key_missing, null, 4), null_ptr, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_get(&store_val, csp_key_missing, &probe), not_found, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_evict(&store_val, csp_key_missing), not_found, &res.guards_ok);
    if (rc != ok) return rc;

    rc = cache_store.fw_cache_store_pin(&store_val, csp_key_small, true);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_evict(&store_val, csp_key_small), busy, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cache_store.fw_cache_store_pin(&store_val, csp_key_small, false);
    if (rc != ok) return rc;
    rc = cache_store.fw_cache_store_evict(&store_val, csp_key_small);
    if (rc != ok) return rc;
    return cspExpect(cache_store.fw_cache_store_get(&store_val, csp_key_small, &probe), not_found, &res.guards_ok);
}

fn cspPostClose(res: *CspResult) i32 {
    var probe: cache_store.Reader = .{};
    var rc = cspExpect(cache_store.fw_cache_store_put(&store_val, csp_key_missing, &blob, 4), not_initialized, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_get(&store_val, csp_key_big, &probe), not_initialized, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_evict(&store_val, csp_key_big), not_initialized, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_pin(&store_val, csp_key_big, true), not_initialized, &res.guards_ok);
    if (rc != ok) return rc;
    rc = cspExpect(cache_store.fw_cache_store_sync(&store_val), not_initialized, &res.guards_ok);
    if (rc != ok) return rc;
    return cspExpect(cache_store.fw_cache_store_close(&store_val), not_initialized, &res.guards_ok);
}

fn cspInitRejects(res: *CspResult) i32 {
    var spare: cache_store.Store = .{};
    var bad = cspCfg(&nor_b, false);
    var rc = cspExpect(cache_store.fw_cache_store_init(&spare, null), null_ptr, &res.guards_ok);
    if (rc != ok) return rc;
    bad.staging_bytes = csp_tiny_staging;
    rc = cspExpect(cache_store.fw_cache_store_init(&spare, &bad), invalid_size, &res.guards_ok);
    if (rc != ok) return rc;
    bad.staging_bytes = staging_val.len;
    bad.overprovision_pct = csp_bad_overprov;
    return cspExpect(cache_store.fw_cache_store_init(&spare, &bad), invalid_arg, &res.guards_ok);
}

fn cspLegUnwind(res: *CspResult) i32 {
    const rc = cache_store.fw_cache_store_close(&store_val);
    if (rc != ok) return rc;
    if (store_val.inited) return invalid_state;
    const closed = cspPostClose(res);
    if (closed != ok) return closed;
    return cspInitRejects(res);
}

fn cspRun(res: *CspResult) i32 {
    res.stage = csp_stage_mount;
    var rc = cspLegMount();
    if (rc == ok) {
        res.stage = csp_stage_seed;
        rc = cspLegSeed(res);
    }
    if (rc == ok) {
        res.stage = csp_stage_paged;
        rc = cspLegPaged(res);
    }
    if (rc == ok) {
        res.stage = csp_stage_replay;
        rc = cspLegReplay(res);
    }
    if (rc == ok) {
        res.stage = csp_stage_guards;
        rc = cspLegGuards(res);
    }
    if (rc == ok) {
        res.stage = csp_stage_unwind;
        rc = cspLegUnwind(res);
    }
    res.status = rc;
    if (rc == ok) res.stage = csp_stage_none;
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
    if (res.status == ok) {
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
    cspPrint("[csp] cache_store paged demo: formatting RAM-backed NOR partition...\r\n");
    var res = CspResult{};
    _ = cspRun(&res);
    cspReport(&res);
    while (true) {
        core.time.delayMs(csp_reemit_ms);
        cspReport(&res);
    }
}
