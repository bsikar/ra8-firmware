const std = @import("std");
const cache_store = @import("fw_cache_store");
pub const lx = @import("lx_nor_ram.zig");

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 0x104;
const k_ra8_err_invalid_size: u16 = 0x105;
const k_ra8_err_not_found: u16 = 0x106;
const k_ra8_err_busy: u16 = 265;
const k_ra8_err_null_ptr: u16 = 0x504;

pub const k_stage_none: u8 = 0;
pub const k_stage_mounted: u8 = 1;
pub const k_stage_seeded: u8 = 2;
pub const k_stage_evicted: u8 = 3;
pub const k_stage_reused: u8 = 4;
pub const k_stage_closed: u8 = 5;
pub const k_stage_remounted: u8 = 6;
pub const k_stage_persisted: u8 = 7;

pub const k_status_ok: u8 = 0;
pub const k_status_err_arg: u8 = 1;
pub const k_status_err_mount: u8 = 2;
pub const k_status_err_seed: u8 = 3;
pub const k_status_err_evict: u8 = 4;
pub const k_status_err_reuse: u8 = 5;
pub const k_status_err_close: u8 = 6;
pub const k_status_err_remount: u8 = 7;
pub const k_status_err_persist: u8 = 8;

const k_demo_key_cover: u32 = 0xC07E5001;
const k_demo_key_tile_a: u32 = 0x11E0A002;
const k_demo_key_tile_b: u32 = 0x11E0B003;
const k_demo_key_tile_c: u32 = 0x11E0C004;
const k_demo_key_tile_d: u32 = 0x11E0D005;

const k_demo_len_cover: u32 = 1400;
const k_demo_len_tile_a: u32 = 300;
const k_demo_len_tile_b: u32 = 900;
const k_demo_len_tile_c: u32 = 1100;
const k_demo_len_tile_d: u32 = 400;

const k_demo_seed_cover: u8 = 0x40;
const k_demo_seed_tile_a: u8 = 0x11;
const k_demo_seed_tile_b: u8 = 0x22;
const k_demo_seed_tile_c: u8 = 0x33;
const k_demo_seed_tile_d: u8 = 0x55;
const k_demo_survivors: u32 = 4;

pub const NorInitFn = *const fn (?*lx.LxNorFlash) callconv(.c) u32;

pub const Ra8CacheStoreEntry = extern struct {
    key: u32 = 0,
    start_sector: u32 = 0,
    byte_len: u32 = 0,
    sector_count: u16 = 0,
    flags: u8 = 0,
    reserved: u8 = 0,
};

pub const Ra8CacheStoreCfg = extern struct {
    nor_flash: ?*lx.LxNorFlash = null,
    nor_driver_init: ?NorInitFn = null,
    name: ?[*:0]const u8 = null,
    index: ?[*]Ra8CacheStoreEntry = null,
    staging: ?[*]u8 = null,
    staging_bytes: u32 = 0,
    logical_sectors: u32 = 0,
    index_cap: u16 = 0,
    overprovision_pct: u8 = 0,
    format: bool = false,
};

pub const Ra8CacheStore = extern struct {
    flash: ?*lx.LxNorFlash = null,
    index: ?[*]Ra8CacheStoreEntry = null,
    staging: ?[*]u8 = null,
    index_cap: u16 = 0,
    checkpoint_dirs: u16 = 0,
    logical_sectors: u32 = 0,
    log_start: u32 = 0,
    data_capacity: u32 = 0,
    live_sectors: u32 = 0,
    next_seq: u32 = 0,
    checkpoint_seq: u32 = 0,
    flash_state: u8 = 0,
    inited: bool = false,
};

pub const Ra8CacheStoreReader = extern struct {
    store: ?*const Ra8CacheStore = null,
    data_start: u32 = 0,
    data_sectors: u32 = 0,
    byte_len: u32 = 0,
};

pub const CacheStoreDemoResult = extern struct {
    status: u8 = k_status_err_arg,
    last_stage: u8 = k_stage_none,
    survivors: u32 = 0,
    evicted_key: u32 = k_demo_key_tile_b,
    evicted_stayed_gone: bool = false,
    pin_survived: bool = false,
};

pub const CacheStoreDemoCfg = extern struct {
    nor_flash: ?*lx.LxNorFlash = null,
    nor_driver_init: ?NorInitFn = null,
    index: ?[*]Ra8CacheStoreEntry = null,
    staging: ?[*]u8 = null,
    scratch: ?[*]u8 = null,
    staging_bytes: u32 = 0,
    scratch_bytes: u32 = 0,
    logical_sectors: u32 = 0,
    index_cap: u16 = 0,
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
inline fn fw_cache_store_close(store: anytype) u16 {
    return cache_store.fw_cache_store_close(@ptrCast(@alignCast(store)));
}

fn demoFill(buf: ?[*]u8, len: u32, seed: u8) void {
    const p = buf orelse return;
    for (0..len) |i| {
        p[i] = seed +% @as(u8, @truncate(i));
    }
}

fn demoMatches(buf: ?[*]const u8, len: u32, seed: u8) bool {
    const p = buf orelse return false;
    for (0..len) |i| {
        if (p[i] != seed +% @as(u8, @truncate(i))) return false;
    }
    return true;
}

fn buildCfg(in: *const CacheStoreDemoCfg, format: bool) Ra8CacheStoreCfg {
    return .{
        .nor_flash = in.nor_flash,
        .nor_driver_init = in.nor_driver_init,
        .name = "rcs_demo",
        .index = in.index,
        .staging = in.staging,
        .staging_bytes = in.staging_bytes,
        .logical_sectors = in.logical_sectors,
        .index_cap = in.index_cap,
        .overprovision_pct = 0,
        .format = format,
    };
}

fn putAndVerify(st: *Ra8CacheStore, key: u32, seed: u8, len: u32, cfg: *const CacheStoreDemoCfg) u16 {
    if (len > cfg.scratch_bytes) return k_ra8_err_invalid_size;
    const scratch = cfg.scratch orelse return k_ra8_err_null_ptr;
    demoFill(scratch, len, seed);
    var rc = fw_cache_store_put(st, key, scratch, len);
    if (rc != k_ra8_ok) return rc;
    var rd = Ra8CacheStoreReader{};
    rc = fw_cache_store_get(st, key, &rd);
    if (rc != k_ra8_ok) return rc;
    if (rd.byte_len != len) return k_ra8_err_invalid_state;
    @memset(scratch[0..len], 0);
    rc = fw_cache_store_read(&rd, 0, scratch, len);
    if (rc != k_ra8_ok) return rc;
    if (!demoMatches(scratch, len, seed)) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn getAndVerify(st: *const Ra8CacheStore, key: u32, seed: u8, len: u32, cfg: *const CacheStoreDemoCfg) u16 {
    const scratch = cfg.scratch orelse return k_ra8_err_null_ptr;
    var rd = Ra8CacheStoreReader{};
    var rc = fw_cache_store_get(st, key, &rd);
    if (rc != k_ra8_ok) return rc;
    if (rd.byte_len != len) return k_ra8_err_invalid_state;
    @memset(scratch[0..len], 0);
    rc = fw_cache_store_read(&rd, 0, scratch, len);
    if (rc != k_ra8_ok) return rc;
    if (!demoMatches(scratch, len, seed)) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn phaseSeed(st: *Ra8CacheStore, cfg: *const CacheStoreDemoCfg) u16 {
    var rc = putAndVerify(st, k_demo_key_cover, k_demo_seed_cover, k_demo_len_cover, cfg);
    if (rc != k_ra8_ok) return rc;
    rc = putAndVerify(st, k_demo_key_tile_a, k_demo_seed_tile_a, k_demo_len_tile_a, cfg);
    if (rc != k_ra8_ok) return rc;
    rc = putAndVerify(st, k_demo_key_tile_b, k_demo_seed_tile_b, k_demo_len_tile_b, cfg);
    if (rc != k_ra8_ok) return rc;
    return putAndVerify(st, k_demo_key_tile_c, k_demo_seed_tile_c, k_demo_len_tile_c, cfg);
}

fn phaseEvict(st: *Ra8CacheStore) u16 {
    var rc = fw_cache_store_pin(st, k_demo_key_cover, true);
    if (rc != k_ra8_ok) return rc;
    rc = fw_cache_store_evict(st, k_demo_key_tile_b);
    if (rc != k_ra8_ok) return rc;
    var rd = Ra8CacheStoreReader{};
    if (fw_cache_store_get(st, k_demo_key_tile_b, &rd) != k_ra8_err_not_found) return k_ra8_err_invalid_state;
    if (fw_cache_store_get(st, k_demo_key_tile_a, &rd) != k_ra8_ok) return k_ra8_err_invalid_state;
    if (fw_cache_store_get(st, k_demo_key_tile_c, &rd) != k_ra8_ok) return k_ra8_err_invalid_state;
    if (fw_cache_store_evict(st, k_demo_key_cover) != k_ra8_err_busy) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn verifySurvivors(st: *const Ra8CacheStore, cfg: *const CacheStoreDemoCfg) u16 {
    var rc = getAndVerify(st, k_demo_key_cover, k_demo_seed_cover, k_demo_len_cover, cfg);
    if (rc != k_ra8_ok) return rc;
    rc = getAndVerify(st, k_demo_key_tile_a, k_demo_seed_tile_a, k_demo_len_tile_a, cfg);
    if (rc != k_ra8_ok) return rc;
    rc = getAndVerify(st, k_demo_key_tile_c, k_demo_seed_tile_c, k_demo_len_tile_c, cfg);
    if (rc != k_ra8_ok) return rc;
    return getAndVerify(st, k_demo_key_tile_d, k_demo_seed_tile_d, k_demo_len_tile_d, cfg);
}

fn phaseRemount(cfg: *const CacheStoreDemoCfg, out: *CacheStoreDemoResult) u16 {
    if (cfg.index) |idx| {
        @memset(idx[0..cfg.index_cap], Ra8CacheStoreEntry{});
    }
    if (cfg.staging) |stg| {
        @memset(stg[0..cfg.staging_bytes], 0);
    }
    const cs2 = buildCfg(cfg, false);
    var st2 = Ra8CacheStore{};
    if (fw_cache_store_init(&st2, &cs2) != k_ra8_ok) {
        out.status = k_status_err_remount;
        return k_ra8_err_invalid_state;
    }
    out.last_stage = k_stage_remounted;
    if (verifySurvivors(&st2, cfg) != k_ra8_ok) {
        out.status = k_status_err_persist;
        return k_ra8_err_invalid_state;
    }
    out.survivors = k_demo_survivors;
    var rd = Ra8CacheStoreReader{};
    if (fw_cache_store_get(&st2, k_demo_key_tile_b, &rd) != k_ra8_err_not_found) {
        out.status = k_status_err_persist;
        return k_ra8_err_invalid_state;
    }
    out.evicted_stayed_gone = true;
    if (fw_cache_store_evict(&st2, k_demo_key_cover) != k_ra8_err_busy) {
        out.status = k_status_err_persist;
        return k_ra8_err_invalid_state;
    }
    out.pin_survived = true;
    _ = fw_cache_store_close(&st2);
    return k_ra8_ok;
}

pub export fn cache_store_demo_run(cfg_opt: ?*const CacheStoreDemoCfg, out_opt: ?*CacheStoreDemoResult) callconv(.c) u16 {
    const out = out_opt orelse return k_ra8_err_null_ptr;
    out.* = .{};
    const cfg = cfg_opt orelse return k_ra8_err_null_ptr;

    const cs = buildCfg(cfg, true);
    var st = Ra8CacheStore{};
    if (fw_cache_store_init(&st, &cs) != k_ra8_ok) {
        out.status = k_status_err_mount;
        return k_ra8_err_invalid_state;
    }
    out.last_stage = k_stage_mounted;

    if (phaseSeed(&st, cfg) != k_ra8_ok) {
        out.status = k_status_err_seed;
        return k_ra8_err_invalid_state;
    }
    out.last_stage = k_stage_seeded;

    if (phaseEvict(&st) != k_ra8_ok) {
        out.status = k_status_err_evict;
        return k_ra8_err_invalid_state;
    }
    out.last_stage = k_stage_evicted;

    if (putAndVerify(&st, k_demo_key_tile_d, k_demo_seed_tile_d, k_demo_len_tile_d, cfg) != k_ra8_ok) {
        out.status = k_status_err_reuse;
        return k_ra8_err_invalid_state;
    }
    out.last_stage = k_stage_reused;

    if (fw_cache_store_close(&st) != k_ra8_ok) {
        out.status = k_status_err_close;
        return k_ra8_err_invalid_state;
    }
    out.last_stage = k_stage_closed;

    if (phaseRemount(cfg, out) != k_ra8_ok) {
        return k_ra8_err_invalid_state;
    }
    out.last_stage = k_stage_persisted;
    out.status = k_status_ok;
    return k_ra8_ok;
}

pub const k_cache_store_demo_ok = k_status_ok;
pub const k_cache_store_demo_stage_persisted = k_stage_persisted;
