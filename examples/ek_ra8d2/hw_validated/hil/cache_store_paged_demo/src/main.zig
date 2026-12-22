//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_cache_store paged-read + crash-replay demo for RA8D2.

const std = @import("std");
const csp_nor = @import("csp_nor.zig");

pub const panic = std.debug.no_panic;

const k_csp_baud: u32 = 115_200;
const k_csp_index_cap: usize = 8;
const k_csp_staging_bytes: usize = 512;
const k_csp_logical_sectors: u32 = 128;
const k_csp_blob_bytes: usize = 1300;
const k_csp_small_bytes: usize = 100;
const k_csp_late_bytes: usize = 300;
const k_csp_window_bytes: u32 = 16;
const k_csp_reemit_ms: u32 = 1000;
const k_csp_radix_dec: u32 = 10;
const k_csp_u32_buf_size: usize = 12;
const k_csp_pattern_mul: u32 = 31;
const k_csp_pattern_add: u32 = 7;
const k_csp_bad_overprov: u8 = 91;
const k_csp_tiny_staging: u32 = 64;
const k_ra8_cache_store_sector_bytes: u32 = 512;

const k_csp_key_big: u32 = 0xC0FF_EE01;
const k_csp_key_small: u32 = 0xC0FF_EE02;
const k_csp_key_late: u32 = 0xC0FF_EE03;
const k_csp_key_missing: u32 = 0xDEAD_BE01;

const k_csp_stage_none: u8 = 0;
const k_csp_stage_mount: u8 = 1;
const k_csp_stage_seed: u8 = 2;
const k_csp_stage_paged: u8 = 3;
const k_csp_stage_replay: u8 = 4;
const k_csp_stage_guards: u8 = 5;
const k_csp_stage_unwind: u8 = 6;

const k_ra8_ok: c_int = 0;
const k_ra8_err_invalid_arg: c_int = 0x103;
const k_ra8_err_invalid_state: c_int = 0x104;
const k_ra8_err_invalid_size: c_int = 0x105;
const k_ra8_err_not_found: c_int = 0x106;
const k_ra8_err_busy: c_int = 0x109;
const k_ra8_err_exists: c_int = 0x10C;
const k_ra8_err_not_initialized: c_int = 0x10F;
const k_ra8_err_out_of_range: c_int = 0x208;
const k_ra8_err_null_ptr: c_int = 0x504;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

// Verified cortex-m85 ABI: sizeof(fw_cache_store_t) == 44, inited @ 41.
const Ra8CacheStore = extern struct {
    raw: [44]u8 align(4),
};
const k_off_store_inited: usize = 41;

// Verified cortex-m85 ABI: sizeof(fw_cache_store_entry_t) == 16.
const Ra8CacheStoreEntry = extern struct {
    raw: [16]u8 align(4),
};

// Verified cortex-m85 ABI: sizeof(fw_cache_store_reader_t) == 16, byte_len @ 12.
const Ra8CacheStoreReader = extern struct {
    raw: [16]u8 align(4),
};
const k_off_reader_byte_len: usize = 12;

const Ra8CacheStoreCfg = extern struct {
    nor_flash: *csp_nor.LxNorFlash,
    nor_driver_init: *const fn (?*csp_nor.LxNorFlash) callconv(.c) c_uint,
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
    status: c_int = k_ra8_ok,
    bytes_verified: u32 = 0,
    recovered: u32 = 0,
    guards_ok: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) c_int {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) c_int {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() c_int {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

extern fn fw_cache_store_init(store: *Ra8CacheStore, cfg: ?*const Ra8CacheStoreCfg) c_int;
extern fn fw_cache_store_put(store: *Ra8CacheStore, key: u32, data: ?[*]const u8, len: u32) c_int;
extern fn fw_cache_store_get(store: *const Ra8CacheStore, key: u32, out_reader: *Ra8CacheStoreReader) c_int;
extern fn fw_cache_store_read(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) c_int;
extern fn fw_cache_store_evict(store: *Ra8CacheStore, key: u32) c_int;
extern fn fw_cache_store_pin(store: *Ra8CacheStore, key: u32, pin: bool) c_int;
extern fn fw_cache_store_sync(store: *Ra8CacheStore) c_int;
extern fn fw_cache_store_close(store: *Ra8CacheStore) c_int;

var s_nor_a: csp_nor.LxNorFlash = undefined;
var s_nor_b: csp_nor.LxNorFlash = undefined;
var s_store: Ra8CacheStore = undefined;
var s_index: [k_csp_index_cap]Ra8CacheStoreEntry = undefined;
var s_staging: [k_csp_staging_bytes]u8 = undefined;
var s_blob: [k_csp_blob_bytes]u8 = undefined;
var s_read: [k_csp_blob_bytes]u8 = undefined;
var s_reader: Ra8CacheStoreReader = undefined;

fn readerByteLen(r: *const Ra8CacheStoreReader) u32 {
    const ptr: *const u32 = @ptrCast(@alignCast(&r.raw[k_off_reader_byte_len]));
    return ptr.*;
}

fn storeInited(s: *const Ra8CacheStore) bool {
    return s.raw[k_off_store_inited] != 0;
}

fn cspPattern(offset: u32, salt: u32) u8 {
    return @truncate((offset *% k_csp_pattern_mul) +% k_csp_pattern_add +% salt);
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

fn cspExpect(got: c_int, want: c_int, counter: *u32) c_int {
    if (got != want) return k_ra8_err_invalid_state;
    counter.* += 1;
    return k_ra8_ok;
}

fn cspCfg(nor: *csp_nor.LxNorFlash, format: bool) Ra8CacheStoreCfg {
    return .{
        .nor_flash = nor,
        .nor_driver_init = csp_nor.csp_nor_init,
        .name = "ra8_cache_paged",
        .index = &s_index,
        .staging = &s_staging,
        .staging_bytes = s_staging.len,
        .logical_sectors = k_csp_logical_sectors,
        .index_cap = k_csp_index_cap,
        .overprovision_pct = 0,
        .format = format,
    };
}

fn cspLegMount() c_int {
    csp_nor.csp_nor_wipe();
    @memset(&s_store.raw, 0);
    const cf = cspCfg(&s_nor_a, true);
    const rc = fw_cache_store_init(&s_store, &cf);
    if (rc != k_ra8_ok) return rc;
    if (!storeInited(&s_store)) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn cspLegSeed(res: *CspResult) c_int {
    _ = res;
    cspFill(&s_blob, 0, k_csp_key_big);
    var rc = fw_cache_store_put(&s_store, k_csp_key_big, &s_blob, k_csp_blob_bytes);
    if (rc != k_ra8_ok) return rc;

    cspFill(s_blob[0..k_csp_small_bytes], 0, k_csp_key_small);
    rc = fw_cache_store_put(&s_store, k_csp_key_small, &s_blob, k_csp_small_bytes);
    if (rc != k_ra8_ok) return rc;

    cspFill(&s_blob, 0, k_csp_key_big);
    rc = fw_cache_store_get(&s_store, k_csp_key_big, &s_reader);
    if (rc != k_ra8_ok) return rc;
    if (readerByteLen(&s_reader) != k_csp_blob_bytes) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn cspWindow(offset: u32, len: u32, res: *CspResult) c_int {
    const rc = fw_cache_store_read(&s_reader, offset, &s_read, len);
    if (rc != k_ra8_ok) return rc;
    if (!cspCheck(s_read[0..len], offset, k_csp_key_big)) return k_ra8_err_invalid_state;
    res.bytes_verified += len;
    return k_ra8_ok;
}

fn cspLegPaged(res: *CspResult) c_int {
    const sector = k_ra8_cache_store_sector_bytes;
    const win = k_csp_window_bytes;
    const total: u32 = k_csp_blob_bytes;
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
    var rc = cspExpect(fw_cache_store_read(&s_reader, total - 2, &s_read, 4), k_ra8_err_out_of_range, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_read(null, 0, &s_read, 4), k_ra8_err_null_ptr, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    return cspExpect(fw_cache_store_read(&s_reader, 0, null, 4), k_ra8_err_null_ptr, &res.guards_ok);
}

fn cspRecover(key: u32, want_len: u32, reader: *Ra8CacheStoreReader, res: *CspResult) c_int {
    const rc = fw_cache_store_get(&s_store, key, reader);
    if (rc != k_ra8_ok) return rc;
    if (readerByteLen(reader) != want_len) return k_ra8_err_invalid_state;
    res.recovered += 1;
    return k_ra8_ok;
}

fn cspLegReplay(res: *CspResult) c_int {
    var rc = fw_cache_store_sync(&s_store);
    if (rc != k_ra8_ok) return rc;
    cspFill(s_blob[0..k_csp_late_bytes], 0, k_csp_key_late);
    rc = fw_cache_store_put(&s_store, k_csp_key_late, &s_blob, k_csp_late_bytes);
    if (rc != k_ra8_ok) return rc;

    @memset(&s_nor_b.raw, 0);
    @memset(&s_store.raw, 0);
    const cf = cspCfg(&s_nor_b, false);
    rc = fw_cache_store_init(&s_store, &cf);
    if (rc != k_ra8_ok) return rc;

    var late: Ra8CacheStoreReader = std.mem.zeroes(Ra8CacheStoreReader);
    var small: Ra8CacheStoreReader = std.mem.zeroes(Ra8CacheStoreReader);
    rc = cspRecover(k_csp_key_late, k_csp_late_bytes, &late, res);
    if (rc != k_ra8_ok) return rc;
    rc = fw_cache_store_read(&late, 0, &s_read, k_csp_late_bytes);
    if (rc != k_ra8_ok) return rc;
    if (!cspCheck(s_read[0..k_csp_late_bytes], 0, k_csp_key_late)) return k_ra8_err_invalid_state;
    res.bytes_verified += k_csp_late_bytes;

    rc = cspRecover(k_csp_key_small, k_csp_small_bytes, &small, res);
    if (rc != k_ra8_ok) return rc;
    rc = cspRecover(k_csp_key_big, k_csp_blob_bytes, &s_reader, res);
    if (rc != k_ra8_ok) return rc;
    return cspWindow(k_ra8_cache_store_sector_bytes - 4, 8, res);
}

fn cspLegGuards(res: *CspResult) c_int {
    var probe: Ra8CacheStoreReader = std.mem.zeroes(Ra8CacheStoreReader);
    var rc = cspExpect(fw_cache_store_put(&s_store, k_csp_key_big, &s_blob, k_csp_small_bytes), k_ra8_err_exists, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_put(&s_store, k_csp_key_missing, &s_blob, 0), k_ra8_err_invalid_size, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_put(&s_store, k_csp_key_missing, null, 4), k_ra8_err_null_ptr, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_get(&s_store, k_csp_key_missing, &probe), k_ra8_err_not_found, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_evict(&s_store, k_csp_key_missing), k_ra8_err_not_found, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;

    rc = fw_cache_store_pin(&s_store, k_csp_key_small, true);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_evict(&s_store, k_csp_key_small), k_ra8_err_busy, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = fw_cache_store_pin(&s_store, k_csp_key_small, false);
    if (rc != k_ra8_ok) return rc;
    rc = fw_cache_store_evict(&s_store, k_csp_key_small);
    if (rc != k_ra8_ok) return rc;
    return cspExpect(fw_cache_store_get(&s_store, k_csp_key_small, &probe), k_ra8_err_not_found, &res.guards_ok);
}

fn cspPostClose(res: *CspResult) c_int {
    var probe: Ra8CacheStoreReader = std.mem.zeroes(Ra8CacheStoreReader);
    var rc = cspExpect(fw_cache_store_put(&s_store, k_csp_key_missing, &s_blob, 4), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_get(&s_store, k_csp_key_big, &probe), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_evict(&s_store, k_csp_key_big), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_pin(&s_store, k_csp_key_big, true), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    rc = cspExpect(fw_cache_store_sync(&s_store), k_ra8_err_not_initialized, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    return cspExpect(fw_cache_store_close(&s_store), k_ra8_err_not_initialized, &res.guards_ok);
}

fn cspInitRejects(res: *CspResult) c_int {
    var spare: Ra8CacheStore = std.mem.zeroes(Ra8CacheStore);
    var bad = cspCfg(&s_nor_b, false);
    var rc = cspExpect(fw_cache_store_init(&spare, null), k_ra8_err_null_ptr, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    bad.staging_bytes = k_csp_tiny_staging;
    rc = cspExpect(fw_cache_store_init(&spare, &bad), k_ra8_err_invalid_size, &res.guards_ok);
    if (rc != k_ra8_ok) return rc;
    bad.staging_bytes = s_staging.len;
    bad.overprovision_pct = k_csp_bad_overprov;
    return cspExpect(fw_cache_store_init(&spare, &bad), k_ra8_err_invalid_arg, &res.guards_ok);
}

fn cspLegUnwind(res: *CspResult) c_int {
    const rc = fw_cache_store_close(&s_store);
    if (rc != k_ra8_ok) return rc;
    if (storeInited(&s_store)) return k_ra8_err_invalid_state;
    const closed = cspPostClose(res);
    if (closed != k_ra8_ok) return closed;
    return cspInitRejects(res);
}

fn cspRun(res: *CspResult) c_int {
    res.stage = k_csp_stage_mount;
    var rc = cspLegMount();
    if (rc == k_ra8_ok) {
        res.stage = k_csp_stage_seed;
        rc = cspLegSeed(res);
    }
    if (rc == k_ra8_ok) {
        res.stage = k_csp_stage_paged;
        rc = cspLegPaged(res);
    }
    if (rc == k_ra8_ok) {
        res.stage = k_csp_stage_replay;
        rc = cspLegReplay(res);
    }
    if (rc == k_ra8_ok) {
        res.stage = k_csp_stage_guards;
        rc = cspLegGuards(res);
    }
    if (rc == k_ra8_ok) {
        res.stage = k_csp_stage_unwind;
        rc = cspLegUnwind(res);
    }
    res.status = rc;
    if (rc == k_ra8_ok) res.stage = k_csp_stage_none;
    return rc;
}

fn cspPanicHalt() noreturn {
    _ = ra8_board_uart_console_flush();
    while (true) asm volatile ("wfi");
}

fn cspSetupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_csp_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) cspPanicHalt();
}

fn cspPrint(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn cspPrintU32(value_in: u32) void {
    var buf: [k_csp_u32_buf_size]u8 = undefined;
    var i: usize = buf.len;
    var value = value_in;
    if (value == 0) {
        i -= 1;
        buf[i] = '0';
    } else {
        while (value != 0 and i > 0) {
            i -= 1;
            buf[i] = @intCast('0' + (value % k_csp_radix_dec));
            value /= k_csp_radix_dec;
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
    ra8_isr_globals_enable();
    cspPrint("[csp] cache_store paged demo: formatting RAM-backed LevelX...\r\n");
    var res = CspResult{};
    _ = cspRun(&res);
    cspReport(&res);
    while (true) {
        ra8_delay_ms(k_csp_reemit_ms);
        cspReport(&res);
    }
}
