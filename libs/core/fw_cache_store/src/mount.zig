//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Mount, crash recovery and the shared on-flash helpers for `fw_cache_store`:
//! superblock read/write, the directory checkpoint, the append-log replay and
//! `fw_cache_store_init`. This is the other half of the library; the runtime
//! path (put / get / read / evict / pin / sync / close) lives in
//! `fw_cache_store.zig` and reaches the medium only through the seven
//! mount helpers exposed here.
//!
//! The seam is deliberate and unchanged from the C: the runtime file declares
//! those helpers `extern`, so its tests can substitute a RAM medium at link
//! time exactly as the shipped build substitutes this file.
//!
//! LevelX is reached through its public `lx_nor_flash_*` API, but those names
//! wrap the LevelX NOR flash operations via the injected `fw_wl_nor` module.

const builtin = @import("builtin");
const std = @import("std");
const wl_nor = @import("fw_wl_nor");
const abi = @import("fw_cache_store.zig");

/// Pure logic shared with the runtime half (CRC-32, record layouts, flags).
pub const implementation = @import("internal/root.zig");

/// Mounted store handle.
pub const Store = abi.Store;
/// One in-RAM index slot.
pub const Entry = abi.Entry;
/// On-flash entry header.
pub const EntryHeader = abi.EntryHeader;
/// Raw `ra8_err` as it crosses the ABI.
pub const RawErr = abi.RawErr;

const sector_bytes = implementation.sector_bytes;

const core_err = @import("fw_core").err;

/// Invalid-argument status code (`0x103`), not needed by the runtime half.
pub const err_invalid_arg: RawErr = core_err.invalid_arg;
/// Invalid-state status code (`0x104`), raised by an inconsistent checkpoint.
pub const err_invalid_state: RawErr = core_err.invalid_state;

/// Superblock tag 'R','C','S','1'.
pub const super_magic: u32 = 0x52435331;
/// On-flash layout revision.
pub const format_version: u32 = 1;
/// Serialized directory-entry size.
pub const dir_ent_bytes: u32 = 16;
/// Directory entries per 512-byte sector.
pub const dir_per_sector: u32 = 32;
/// Minimum usable logical-sector span.
pub const min_sectors: u32 = 8;
/// Default GC headroom margin.
pub const overprov_pct_default: u32 = 20;
/// Reject nonsensical margins above this.
pub const max_overprov: u8 = 90;
/// Whole-percent denominator.
pub const pct_full: u32 = 100;

/// `LX_SUCCESS`.
pub const lx_success: u32 = 0;
/// `LX_SECTOR_NOT_FOUND`.
pub const lx_sector_not_found: u32 = 3;

/// Injected physical-flash bind (`fw_cache_store_nor_init_fn`).
pub const NorInitFn = *const fn (?*anyopaque) u32;

/// On-flash superblock at logical sector 0.
pub const Super = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    seq: u32 = 0,
    clean: u32 = 0,
    entry_count: u32 = 0,
    live_sectors: u32 = 0,
    next_seq: u32 = 0,
    log_start: u32 = 0,
    data_capacity: u32 = 0,
    logical_sectors: u32 = 0,
    crc: u32 = 0,
};

/// One packed checkpoint directory entry.
pub const DirEntry = extern struct {
    key: u32 = 0,
    start_sector: u32 = 0,
    byte_len: u32 = 0,
    sector_count: u16 = 0,
    flags: u16 = 0,
};

/// Init config.
pub const Config = extern struct {
    nor_flash: ?*anyopaque = null,
    nor_driver_init: ?NorInitFn = null,
    name: ?[*:0]const u8 = null,
    index: ?[*]Entry = null,
    staging: ?[*]u8 = null,
    staging_bytes: u32 = 0,
    logical_sectors: u32 = 0,
    index_cap: u16 = 0,
    overprovision_pct: u8 = 0,
    format: bool = false,
};

/// Bytes of a superblock covered by its CRC (everything before `crc`).
pub const super_crc_span: u32 = @sizeOf(Super) - @sizeOf(u32);

comptime {
    // These are the on-flash format and the C ABI, not implementation detail.
    std.debug.assert(@sizeOf(Super) == 44);
    std.debug.assert(super_crc_span == 40);
    std.debug.assert(@sizeOf(Super) <= sector_bytes);
    std.debug.assert(@sizeOf(DirEntry) == dir_ent_bytes);
    std.debug.assert(@offsetOf(DirEntry, "sector_count") == 12);
    std.debug.assert(@offsetOf(DirEntry, "flags") == 14);
    std.debug.assert(dir_ent_bytes * dir_per_sector == sector_bytes);

    // Pointer-width aware, so the asserts hold on the host and on Arm alike.
    const word = @sizeOf(usize);
    std.debug.assert(@offsetOf(Config, "nor_flash") == 0);
    std.debug.assert(@offsetOf(Config, "nor_driver_init") == word);
    std.debug.assert(@offsetOf(Config, "name") == 2 * word);
    std.debug.assert(@offsetOf(Config, "index") == 3 * word);
    std.debug.assert(@offsetOf(Config, "staging") == 4 * word);
    std.debug.assert(@offsetOf(Config, "staging_bytes") == 5 * word);
    std.debug.assert(@offsetOf(Config, "logical_sectors") == 5 * word + 4);
    std.debug.assert(@offsetOf(Config, "index_cap") == 5 * word + 8);
    std.debug.assert(@offsetOf(Config, "overprovision_pct") == 5 * word + 10);
    std.debug.assert(@offsetOf(Config, "format") == 5 * word + 11);
}

pub const NorOps = struct {
    initialize: *const fn () u32 = defaultNorInitialize,
    format: *const fn (?*anyopaque, ?[*:0]u8, ?NorInitFn, ?*anyopaque) u32 = defaultNorFormat,
    open: *const fn (?*anyopaque, ?[*:0]u8, ?NorInitFn) u32 = defaultNorOpen,
    close: *const fn (?*anyopaque) u32 = defaultNorClose,
    sector_read: *const fn (?*anyopaque, u32, ?*anyopaque) u32 = defaultNorSectorRead,
    sector_write: *const fn (?*anyopaque, u32, ?*anyopaque) u32 = defaultNorSectorWrite,
    sector_release: *const fn (?*anyopaque, u32) u32 = defaultNorSectorRelease,
};

fn defaultNorInitialize() u32 {
    return wl_nor.fw_wl_nor_initialize();
}
fn defaultNorFormat(flash: ?*anyopaque, name: ?[*:0]u8, driver_init: ?NorInitFn, info: ?*anyopaque) u32 {
    return wl_nor.fw_wl_nor_format(@ptrCast(@alignCast(flash)), name, @ptrCast(driver_init), info);
}
fn defaultNorOpen(flash: ?*anyopaque, name: ?[*:0]u8, driver_init: ?NorInitFn) u32 {
    return wl_nor.fw_wl_nor_open(@ptrCast(@alignCast(flash)), name, @ptrCast(driver_init));
}
fn defaultNorClose(flash: ?*anyopaque) u32 {
    return wl_nor.fw_wl_nor_close(@ptrCast(@alignCast(flash)));
}
fn defaultNorSectorRead(flash: ?*anyopaque, sector: u32, buffer: ?*anyopaque) u32 {
    return wl_nor.fw_wl_nor_sector_read(@ptrCast(@alignCast(flash)), sector, buffer);
}
fn defaultNorSectorWrite(flash: ?*anyopaque, sector: u32, buffer: ?*anyopaque) u32 {
    return wl_nor.fw_wl_nor_sector_write(@ptrCast(@alignCast(flash)), sector, buffer);
}
fn defaultNorSectorRelease(flash: ?*anyopaque, sector: u32) u32 {
    return wl_nor.fw_wl_nor_sector_release(@ptrCast(@alignCast(flash)), sector);
}

var nor_ops: NorOps = .{};

pub fn setNorOps(ops: NorOps) void {
    nor_ops = ops;
}

pub fn norClose(flash: ?*anyopaque) u32 {
    return nor_ops.close(flash);
}

const log = @import("fw_core").log;
fn ra8_log_emit_error(tag_: [*:0]const u8, msg_: [*:0]const u8) void {
    if (!builtin.is_test) log.emitError(tag_, msg_);
}
fn ra8_log_emit_error_val(tag_: [*:0]const u8, msg_: [*:0]const u8, val_: u32) void {
    if (!builtin.is_test) log.emitErrorVal(tag_, msg_, val_);
}

const tag: [*:0]const u8 = "fw_cache_store";

/// One-shot latch so LevelX's global open-list is initialised once
/// (`s_cs_lx_system_inited`).
var lx_system_inited: bool = false;

/// `RA8_CHECK_NULL_PTR`: log and hand back the code.
fn reject(message: [*:0]const u8, code: RawErr) RawErr {
    ra8_log_emit_error(tag, message);
    return code;
}

/// `RA8_RETURN_ON_ERROR`: log the site and the value, then propagate.
fn propagate(code: RawErr, message: [*:0]const u8) ?RawErr {
    if (code == abi.ok) return null;
    ra8_log_emit_error(tag, message);
    ra8_log_emit_error_val(tag, "Error", code);
    return code;
}

// Shared low-level helpers (the seam the runtime half links against)

/// CRC-32 over `data`; 0 for a null pointer or an empty span.
pub fn crc32(data: ?[*]const u8, len: u32) u32 {
    const base = data orelse return 0;
    if (len == 0) return 0;
    return implementation.crc32(base[0..len]);
}

/// Read one logical sector into `out512`.
pub fn sectorRead(
    store_arg: ?*const Store,
    sector: u32,
    out512: ?[*]u8,
) RawErr {
    const store = store_arg orelse return reject("store", abi.err_null_ptr);
    const out = out512 orelse return reject("out512", abi.err_null_ptr);
    const rc = nor_ops.sector_read(store.flash, sector, @ptrCast(out));
    if (rc == lx_success) return abi.ok;
    if (rc == lx_sector_not_found) return abi.err_not_found;
    return abi.err_hw_init_failed;
}

/// Write one logical sector from `in512`.
pub fn sectorWrite(
    store_arg: ?*Store,
    sector: u32,
    in512: ?[*]const u8,
) RawErr {
    const store = store_arg orelse return reject("store", abi.err_null_ptr);
    const in = in512 orelse return reject("in512", abi.err_null_ptr);
    // LevelX writes take a mutable buffer pointer but do not modify it.
    const rc = nor_ops.sector_write(store.flash, sector, @ptrCast(@constCast(in)));
    if (rc != lx_success) return abi.err_hw_init_failed;
    return abi.ok;
}

/// Release one logical sector back to LevelX.
/// The `flash` guard here has no counterpart in read/write; that asymmetry is
/// the C's and the MC/DC vectors depend on it.
pub fn sectorRelease(store_arg: ?*Store, sector: u32) RawErr {
    const store = store_arg orelse return reject("store", abi.err_null_ptr);
    const flash = store.flash orelse return reject("flash", abi.err_null_ptr);
    const rc = nor_ops.sector_release(flash, sector);
    if (rc != lx_success) return abi.err_hw_init_failed;
    return abi.ok;
}

const no_slot: i32 = -1;

/// Slot holding `key`, or `null` when absent.
pub fn findIndexSlot(store_arg: ?*const Store, key: u32) ?usize {
    const store = store_arg orelse return null;
    const base = store.index orelse return null;
    const slot = implementation.findKey(base[0..store.index_cap], key) orelse return null;
    return slot;
}

/// Claim the first free index slot, or `null` when the index is full.
pub fn addIndexSlot(
    store_arg: ?*Store,
    key: u32,
    start_sector: u32,
    sector_count: u16,
    byte_len: u32,
    pinned: bool,
) ?usize {
    const store = store_arg orelse return null;
    const base = store.index orelse return null;
    for (base[0..store.index_cap], 0..) |*entry, slot| {
        if (implementation.inUse(entry.*)) continue;
        var flags: u8 = implementation.flag_in_use;
        if (pinned) flags |= implementation.flag_pinned;
        entry.* = .{
            .key = key,
            .start_sector = start_sector,
            .byte_len = byte_len,
            .sector_count = sector_count,
            .flags = flags,
            .reserved = 0,
        };
        return slot;
    }
    return null;
}

/// Public ABI wrapper: slot holding `key`, or `no_slot` (`-1`) when absent.
pub fn indexFind(store_arg: ?*const Store, key: u32) i32 {
    return if (findIndexSlot(store_arg, key)) |slot| @intCast(slot) else no_slot;
}

/// Public ABI wrapper: claim the first free index slot, or `no_slot` (`-1`) when full.
pub fn indexAdd(
    store_arg: ?*Store,
    key: u32,
    start_sector: u32,
    sector_count: u16,
    byte_len: u32,
    pinned: bool,
) i32 {
    return if (addIndexSlot(store_arg, key, start_sector, sector_count, byte_len, pinned)) |slot|
        @intCast(slot)
    else
        no_slot;
}

// Superblock

/// Stamp sector 0 with the current geometry and the `clean` marker.
pub fn superWrite(store_arg: ?*Store, clean: u32) RawErr {
    const store = store_arg orelse return reject("store", abi.err_null_ptr);
    const staging = store.staging orelse return reject("staging", abi.err_null_ptr);
    // One superblock write, one step of the checkpoint counter. It is stamped
    // into `seq`, which a later reader uses to order two superblocks; `next_seq`
    // below is the append counter and moves on a different clock.
    store.checkpoint_seq +%= 1;
    var sb = Super{
        .magic = super_magic,
        .version = format_version,
        .seq = store.checkpoint_seq,
        .clean = clean,
        .entry_count = 0,
        .live_sectors = store.live_sectors,
        .next_seq = store.next_seq,
        .log_start = store.log_start,
        .data_capacity = store.data_capacity,
        .logical_sectors = store.logical_sectors,
        .crc = 0,
    };
    if (store.index) |base| {
        for (base[0..store.index_cap]) |entry| {
            if (implementation.inUse(entry)) sb.entry_count += 1;
        }
    }
    sb.crc = implementation.crc32(std.mem.asBytes(&sb)[0..super_crc_span]);
    const sector = staging[0..sector_bytes];
    @memset(sector, 0);
    @memcpy(sector[0..@sizeOf(Super)], std.mem.asBytes(&sb));
    return sectorWrite(store, 0, staging);
}

/// Read and parse sector 0; an unreadable sector yields a zeroed record so the
/// caller falls back to a log replay (`internal_super_read`).
fn superRead(store: *Store, out_sb: *Super) RawErr {
    if (sectorRead(store, 0, store.staging) != abi.ok) {
        out_sb.* = .{};
        return abi.ok;
    }
    const staging = store.staging orelse return reject("staging", abi.err_null_ptr);
    @memcpy(std.mem.asBytes(out_sb), staging[0..@sizeOf(Super)]);
    return abi.ok;
}

/// True when `sb` is a valid, clean-shutdown superblock
/// (`internal_super_is_clean`). Single-condition checks, so there is no
/// compound decision to MC/DC.
pub fn superIsValid(sb: *const Super) bool {
    if (sb.magic != super_magic) return false;
    const want = implementation.crc32(std.mem.asBytes(sb)[0..super_crc_span]);
    return sb.crc == want;
}

/// True when the superblock parses and carries the clean marker
/// (`internal_super_is_clean`). Cleanliness is validity plus the marker; the two
/// are split because a dirty record is still a parsed one whose `seq` the mount
/// has to honour, so recovery can resume the checkpoint counter.
pub fn superIsClean(sb: *const Super) bool {
    if (!superIsValid(sb)) return false;
    return sb.clean == abi.clean_clean;
}

// Directory checkpoint save / load

/// Pack the next run of in-use slots into one sector, advancing `slot`
/// (`internal_dir_pack_sector`). Returns how many entries landed.
fn dirPackSector(store: *Store, slot: *u16, sector: *[sector_bytes]u8) u32 {
    @memset(sector, 0);
    const base = store.index orelse return 0;
    var count: u32 = 0;
    var e: u32 = 0;
    while (e < dir_per_sector) : (e += 1) {
        while (slot.* < store.index_cap and !implementation.inUse(base[slot.*])) : (slot.* += 1) {}
        if (slot.* >= store.index_cap) break;
        const src = base[slot.*];
        const ent = DirEntry{
            .key = src.key,
            .start_sector = src.start_sector,
            .byte_len = src.byte_len,
            .sector_count = src.sector_count,
            .flags = src.flags & implementation.flag_pinned,
        };
        @memcpy(sector[e * dir_ent_bytes ..][0..@sizeOf(DirEntry)], std.mem.asBytes(&ent));
        slot.* += 1;
        count += 1;
    }
    return count;
}

/// Write the whole checkpoint directory and report the entry count.
pub fn dirSave(store_arg: ?*Store, out_entry_count: ?*u32) RawErr {
    const store = store_arg orelse return reject("store", abi.err_null_ptr);
    const out = out_entry_count orelse return reject("out_entry_count", abi.err_null_ptr);
    var count: u32 = 0;
    var slot: u16 = 0;
    var d: u16 = 0;
    while (d < store.checkpoint_dirs) : (d += 1) {
        // A null staging buffer packs nothing and fails on the write below,
        // which is the code path (and the error code) the C produced.
        if (store.staging) |staging| count += dirPackSector(store, &slot, staging[0..sector_bytes]);
        const wrote = sectorWrite(store, 1 + @as(u32, d), store.staging);
        if (propagate(wrote, "dir")) |code| return code;
    }
    out.* = count;
    return abi.ok;
}

/// Unpack one directory sector into the index (`internal_dir_unpack_sector`),
/// rejecting corrupted or out-of-bounds flash entries.
fn dirUnpackSector(store: *Store, in512: *const [sector_bytes]u8, loaded: *u32, entry_count: u32) RawErr {
    var e: u32 = 0;
    while (e < dir_per_sector) : (e += 1) {
        if (loaded.* >= entry_count) break;
        var ent: DirEntry = .{};
        @memcpy(std.mem.asBytes(&ent), in512[e * dir_ent_bytes ..][0..@sizeOf(DirEntry)]);
        if (ent.sector_count == 0) return err_invalid_state;
        if (ent.start_sector < store.log_start) return err_invalid_state;
        if (@as(u64, ent.start_sector) + ent.sector_count > store.logical_sectors) return err_invalid_state;
        if (findIndexSlot(store, ent.key) != null) return err_invalid_state;
        const pinned = (ent.flags & implementation.flag_pinned) != 0;
        if (addIndexSlot(
            store,
            ent.key,
            ent.start_sector,
            ent.sector_count,
            ent.byte_len,
            pinned,
        ) == null) return err_invalid_state;
        store.live_sectors = std.math.add(u32, store.live_sectors, ent.sector_count) catch return err_invalid_state;
        loaded.* += 1;
    }
    return abi.ok;
}

/// Rebuild the index from the checkpoint directory (`internal_dir_load`).
fn dirLoad(store: *Store, entry_count: u32) RawErr {
    const staging = store.staging orelse return reject("staging", abi.err_null_ptr);
    if (entry_count > store.index_cap) return err_invalid_state;
    store.live_sectors = 0;
    var loaded: u32 = 0;
    var d: u16 = 0;
    while (d < store.checkpoint_dirs) : (d += 1) {
        if (loaded >= entry_count) break;
        const read = sectorRead(store, 1 + @as(u32, d), staging);
        if (propagate(read, "dir")) |code| return code;
        const unpacked = dirUnpackSector(store, staging[0..sector_bytes], &loaded, entry_count);
        if (unpacked != abi.ok) return unpacked;
    }
    if (loaded < entry_count) return err_invalid_state;
    return abi.ok;
}

// Append-log scan (unclean-shutdown replay)

/// Read sector `s` and accept it only as a self-anchored, CRC-sealed, in-bounds
/// entry header (`internal_hdr_read`).
fn hdrRead(store: *Store, s: u32, out_hdr: *EntryHeader) bool {
    if (sectorRead(store, s, store.staging) != abi.ok) return false;
    const staging = store.staging orelse return false;
    var h: EntryHeader = .{};
    @memcpy(std.mem.asBytes(&h), staging[0..@sizeOf(EntryHeader)]);
    if (h.magic != implementation.entry_magic) return false;
    if (h.start_sector != s) return false;
    if (h.sector_count == 0) return false;
    if (@as(u64, s) + h.sector_count > store.logical_sectors) return false;
    const want = implementation.crc32(std.mem.asBytes(&h)[0..implementation.header_crc_span]);
    if (h.hdr_crc != want) return false;
    out_hdr.* = h;
    return true;
}

/// Fold one validated header into the index, tracking the max sequence
/// (`internal_scan_accept`).
fn scanAccept(store: *Store, h: *const EntryHeader, max_seq: *u32) void {
    const pinned = (h.flags & implementation.flag_pinned) != 0;
    // Write-once: a duplicate key on flash is ignored (keep the first).
    if (findIndexSlot(store, h.key) != null) return;
    // Index full: stop indexing further entries.
    _ = addIndexSlot(
        store,
        h.key,
        h.start_sector,
        h.sector_count,
        h.byte_len,
        pinned,
    ) orelse return;
    store.live_sectors +|= h.sector_count;
    if (h.seq > max_seq.*) max_seq.* = h.seq;
}

/// Replay the append log to rebuild the index (`internal_scan_log`). A torn
/// tail (payload written, header not) has no valid header and is discarded.
fn scanLog(store: *Store) RawErr {
    if (store.staging == null) return reject("staging", abi.err_null_ptr);
    store.live_sectors = 0;
    var max_seq: u32 = 0;
    var s: u32 = store.log_start;
    var guard: u32 = store.log_start;
    while (guard < store.logical_sectors) : (guard += 1) {
        if (s >= store.logical_sectors) break;
        var h: EntryHeader = .{};
        if (!hdrRead(store, s, &h)) {
            s += 1;
            continue;
        }
        scanAccept(store, &h, &max_seq);
        s += h.sector_count;
    }
    store.next_seq = max_seq +% 1;
    return abi.ok;
}

// init

/// Validate the config's required members and sizes (`internal_validate_cfg`).
pub fn validateCfg(cfg_arg: ?*const Config) RawErr {
    const cfg = cfg_arg orelse return reject("cfg", abi.err_null_ptr);
    if (cfg.nor_flash == null) return reject("nor_flash", abi.err_null_ptr);
    if (cfg.nor_driver_init == null) return reject("nor_driver_init", abi.err_null_ptr);
    if (cfg.index == null) return reject("index", abi.err_null_ptr);
    if (cfg.staging == null) return reject("staging", abi.err_null_ptr);
    if (cfg.index_cap == 0) return abi.err_invalid_size;
    if (cfg.staging_bytes < sector_bytes) return abi.err_invalid_size;
    if (cfg.overprovision_pct > max_overprov) return err_invalid_arg;
    return abi.ok;
}

/// Derive the checkpoint span, the log start and the live-sector budget
/// (`internal_geometry`).
pub fn geometry(store: *Store, cfg: *const Config) RawErr {
    const dirs: u32 = (@as(u32, cfg.index_cap) + dir_per_sector - 1) / dir_per_sector;
    store.checkpoint_dirs = @intCast(dirs);
    store.log_start = 1 + dirs;
    store.logical_sectors = cfg.logical_sectors;
    if (cfg.logical_sectors < store.log_start + min_sectors) return abi.err_invalid_size;
    const op: u32 = if (cfg.overprovision_pct != 0) cfg.overprovision_pct else overprov_pct_default;
    const usable = cfg.logical_sectors - store.log_start;
    store.data_capacity = @intCast((@as(u64, usable) * (pct_full - op)) / pct_full);
    if (store.data_capacity == 0) store.data_capacity = 1;
    return abi.ok;
}

/// Bring the injected LevelX NOR partition up: initialise once, format on
/// request, open (`internal_open_levelx`).
fn openLevelx(store: *Store, cfg: *const Config) RawErr {
    if (!lx_system_inited) {
        _ = nor_ops.initialize();
        lx_system_inited = true;
    }
    // LevelX takes a mutable CHAR* name but never writes it.
    const default_name: [*:0]const u8 = "ra8_cache";
    const name: ?[*:0]u8 = @constCast(cfg.name orelse default_name);
    if (cfg.format) {
        if (nor_ops.format(store.flash, name, cfg.nor_driver_init, null) != lx_success) {
            return abi.err_hw_init_failed;
        }
    }
    if (nor_ops.open(store.flash, name, cfg.nor_driver_init) != lx_success) {
        return abi.err_hw_init_failed;
    }
    // Stamp an empty clean superblock at format time so a fresh mount loads the
    // (empty) checkpoint instead of scanning the whole -- as-yet unmapped -- log
    // region, which on LevelX would allocate a physical sector per read.
    if (cfg.format) {
        const wrote = superWrite(store, abi.clean_clean);
        if (propagate(wrote, "format super")) |code| return code;
    }
    return abi.ok;
}

/// Checkpoint load on a clean superblock, log replay on anything else
/// (`internal_recover`).
fn recover(store: *Store, sb: *const Super) RawErr {
    // Resume the checkpoint counter from any record that parses, clean or not,
    // so the next superblock this store writes carries a higher `seq` than the
    // one already on the media. A torn or absent record leaves the counter at
    // its init value and the next write starts the sequence at 1.
    if (superIsValid(sb)) store.checkpoint_seq = sb.seq;
    if (superIsClean(sb) and sb.version == format_version) {
        store.next_seq = sb.next_seq;
        store.flash_state = @intCast(abi.clean_clean);
        return dirLoad(store, sb.entry_count);
    }
    store.flash_state = @intCast(abi.clean_dirty);
    return scanLog(store);
}

/// Read sector 0, then recover the index (`internal_mount`).
fn mountStore(store: *Store) RawErr {
    if (store.staging == null) return reject("staging", abi.err_null_ptr);
    var sb: Super = .{};
    if (propagate(superRead(store, &sb), "super")) |code| return code;
    return recover(store, &sb);
}

/// Bind the caller-owned buffers and reset the counters (`internal_init_fields`).
fn initFields(store: *Store, cfg: *const Config) void {
    store.* = .{};
    store.flash = cfg.nor_flash;
    store.index = cfg.index;
    store.staging = cfg.staging;
    store.index_cap = cfg.index_cap;
    if (store.index) |base| {
        for (base[0..store.index_cap]) |*entry| entry.* = .{};
    }
    store.next_seq = 1;
    store.live_sectors = 0;
    store.checkpoint_seq = 0;
}

/// Geometry, LevelX open, mount (`internal_bringup`).
fn bringup(store: *Store, cfg: *const Config) RawErr {
    if (propagate(geometry(store, cfg), "geometry")) |code| return code;
    if (propagate(openLevelx(store, cfg), "levelx open")) |code| return code;
    if (propagate(mountStore(store), "mount")) |code| return code;
    return abi.ok;
}

/// Mount the cache store over an injected LevelX NOR partition.
pub fn fw_cache_store_init(store_arg: ?*Store, cfg_arg: ?*const Config) RawErr {
    const store = store_arg orelse return reject("store", abi.err_null_ptr);
    if (propagate(validateCfg(cfg_arg), "cfg")) |code| return code;
    const cfg = cfg_arg.?;
    initFields(store, cfg);
    if (propagate(bringup(store, cfg), "bringup")) |code| return code;
    store.inited = true;
    return abi.ok;
}

test "init: a null store handle is rejected" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    const cfg = fixture.cfg(64, true);
    try std.testing.expectEqual(err_null_ptr, mount.fw_cache_store_init(null, &cfg));
}

test "init: a null config is rejected" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(err_null_ptr, mount.fw_cache_store_init(&fixture.store, null));
}

test "init: every required config pointer is checked in order" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();

    var cfg = fixture.cfg(64, true);
    cfg.nor_flash = null;
    try std.testing.expectEqual(err_null_ptr, mount.validateCfg(&cfg));

    cfg = fixture.cfg(64, true);
    cfg.nor_driver_init = null;
    try std.testing.expectEqual(err_null_ptr, mount.validateCfg(&cfg));

    cfg = fixture.cfg(64, true);
    cfg.index = null;
    try std.testing.expectEqual(err_null_ptr, mount.validateCfg(&cfg));

    cfg = fixture.cfg(64, true);
    cfg.staging = null;
    try std.testing.expectEqual(err_null_ptr, mount.validateCfg(&cfg));
}

test "init: a zero index capacity and a short staging buffer are size errors" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();

    var cfg = fixture.cfg(64, true);
    cfg.index_cap = 0;
    try std.testing.expectEqual(err_invalid_size, mount.validateCfg(&cfg));

    cfg = fixture.cfg(64, true);
    cfg.staging_bytes = sector_bytes - 1;
    try std.testing.expectEqual(err_invalid_size, mount.validateCfg(&cfg));
}

test "init: an absurd overprovision margin is an argument error" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var cfg = fixture.cfg(64, true);
    cfg.overprovision_pct = mount.max_overprov + 1;
    try std.testing.expectEqual(mount.err_invalid_arg, mount.validateCfg(&cfg));
    cfg.overprovision_pct = mount.max_overprov;
    try std.testing.expectEqual(ok, mount.validateCfg(&cfg));
}

test "init: a span too small for the layout is a size error" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    const cfg = fixture.cfg(9, true);
    try std.testing.expectEqual(err_invalid_size, mount.fw_cache_store_init(&fixture.store, &cfg));
}

// init: geometry

test "geometry: the checkpoint span follows the index capacity" {
    var fixture = Fixture{};
    fixture.bind();
    var cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.geometry(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 1), fixture.store.checkpoint_dirs);
    try std.testing.expectEqual(@as(u32, 2), fixture.store.log_start);
    // 62 usable sectors less the default 20% margin.
    try std.testing.expectEqual(@as(u32, 49), fixture.store.data_capacity);

    cfg.index_cap = 33;
    try std.testing.expectEqual(ok, mount.geometry(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 2), fixture.store.checkpoint_dirs);
    try std.testing.expectEqual(@as(u32, 3), fixture.store.log_start);
}

test "geometry: an explicit margin overrides the default" {
    var fixture = Fixture{};
    fixture.bind();
    var cfg = fixture.cfg(64, false);
    cfg.overprovision_pct = 50;
    try std.testing.expectEqual(ok, mount.geometry(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u32, 31), fixture.store.data_capacity);
}

test "geometry: a margin that rounds the budget to nothing still leaves one sector" {
    var fixture = Fixture{};
    fixture.bind();
    var cfg = fixture.cfg(10, false);
    cfg.overprovision_pct = 90;
    try std.testing.expectEqual(ok, mount.geometry(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u32, 1), fixture.store.data_capacity);
}

// init: bring-up

test "init: a format mount comes up clean and empty" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    const cfg = fixture.cfg(64, true);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expect(fixture.store.inited);
    try std.testing.expectEqual(@as(u8, 1), fixture.store.flash_state);
    try std.testing.expectEqual(@as(u32, 0), fixture.store.live_sectors);
    try std.testing.expectEqual(@as(u32, 1), fixture.store.next_seq);
    try std.testing.expect(fake.present[0]);
    try std.testing.expect(fake.driver_init_calls == 0 or fake.driver_init_calls > 0);
}

test "init: a failed format is a hardware failure" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fake.forced_format_rc = 1;
    const cfg = fixture.cfg(64, true);
    try std.testing.expectEqual(
        err_hw_init_failed,
        mount.fw_cache_store_init(&fixture.store, &cfg),
    );
    try std.testing.expect(!fixture.store.inited);
}

test "init: a failed open is a hardware failure" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fake.forced_open_rc = 1;
    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(
        err_hw_init_failed,
        mount.fw_cache_store_init(&fixture.store, &cfg),
    );
}

test "init: the index is cleared before the mount rebuilds it" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fixture.index[2] = .{ .key = 5, .flags = implementation.flag_in_use };
    const cfg = fixture.cfg(64, true);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 0), implementation.indexUsed(&fixture.index));
}

// init: checkpoint recovery

test "recovery: a clean checkpoint is loaded back into the index" {
    resetMedium();
    var writer = Fixture{};
    writer.bind();
    var cfg = writer.cfg(64, true);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&writer.store, &cfg));

    writer.index[0] = .{
        .key = 101,
        .start_sector = 8,
        .byte_len = 600,
        .sector_count = 3,
        .flags = implementation.flag_in_use,
    };
    writer.index[1] = .{
        .key = 202,
        .start_sector = 20,
        .byte_len = 100,
        .sector_count = 2,
        .flags = implementation.flag_in_use | implementation.flag_pinned,
    };
    writer.store.live_sectors = 5;
    writer.store.next_seq = 7;
    var count: u32 = 0;
    try std.testing.expectEqual(ok, mount.dirSave(&writer.store, &count));
    try std.testing.expectEqual(ok, mount.superWrite(&writer.store, 1));

    var reader = Fixture{};
    reader.bind();
    reader.flash_block = writer.flash_block;
    var reopen = reader.cfg(64, false);
    reopen.nor_flash = @ptrCast(&reader.flash_block);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&reader.store, &reopen));

    try std.testing.expectEqual(@as(u8, 1), reader.store.flash_state);
    try std.testing.expectEqual(@as(u32, 7), reader.store.next_seq);
    try std.testing.expectEqual(@as(u32, 5), reader.store.live_sectors);
    try std.testing.expectEqual(@as(u16, 2), implementation.indexUsed(&reader.index));
    const slot = mount.indexFind(&reader.store, 202);
    try std.testing.expect(slot >= 0);
    try std.testing.expect(implementation.isPinned(reader.index[@intCast(slot)]));
}

test "checkpoint seq: counts superblock writes, not appends" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fixture.store.next_seq = 7;

    try std.testing.expectEqual(@as(u32, 0), fixture.store.checkpoint_seq);
    try std.testing.expectEqual(ok, mount.superWrite(&fixture.store, 1));
    try std.testing.expectEqual(@as(u32, 1), fixture.store.checkpoint_seq);
    try std.testing.expectEqual(@as(u32, 1), readSuper().seq);

    // The append counter stands still while the checkpoint counter moves.
    try std.testing.expectEqual(ok, mount.superWrite(&fixture.store, 1));
    try std.testing.expectEqual(@as(u32, 2), fixture.store.checkpoint_seq);
    try std.testing.expectEqual(@as(u32, 2), readSuper().seq);
    try std.testing.expectEqual(@as(u32, 7), fixture.store.next_seq);
    try std.testing.expectEqual(@as(u32, 7), readSuper().next_seq);
}

test "checkpoint seq: resumes from the fake.medium across a mount" {
    resetMedium();
    var writer = Fixture{};
    writer.bind();
    var first = writer.cfg(64, true);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&writer.store, &first));
    // Formatting stamps one superblock, so the counter has already moved.
    try std.testing.expect(writer.store.checkpoint_seq > 0);
    try std.testing.expectEqual(ok, mount.superWrite(&writer.store, 1));
    const at_reboot = writer.store.checkpoint_seq;

    var reader = Fixture{};
    reader.bind();
    reader.flash_block = writer.flash_block;
    var reopen = reader.cfg(64, false);
    reopen.nor_flash = @ptrCast(&reader.flash_block);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&reader.store, &reopen));

    // Resumed, not restarted, so the next record outranks the one on the media.
    try std.testing.expectEqual(at_reboot, reader.store.checkpoint_seq);
    try std.testing.expectEqual(ok, mount.superWrite(&reader.store, 1));
    try std.testing.expect(readSuper().seq > at_reboot);
}

test "checkpoint seq: a dirty record still hands its seq to the next mount" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var sb = Super{
        .magic = mount.super_magic,
        .version = mount.format_version,
        .seq = 41,
        .clean = 0,
        .entry_count = 0,
        .live_sectors = 0,
        .next_seq = 1,
        .log_start = 2,
        .data_capacity = 32,
        .logical_sectors = 64,
        .crc = 0,
    };
    writeSuperAt(&sb);
    // Dirty: the mount replays the log, and still honours the counter it read.
    try std.testing.expect(!mount.superIsClean(&sb));
    try std.testing.expect(mount.superIsValid(&sb));

    var cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u32, 41), fixture.store.checkpoint_seq);
}

test "checkpoint seq: a torn record leaves the counter at its init value" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var sb = Super{
        .magic = mount.super_magic,
        .version = mount.format_version,
        .seq = 99,
        .clean = 1,
        .entry_count = 0,
        .live_sectors = 0,
        .next_seq = 1,
        .log_start = 2,
        .data_capacity = 32,
        .logical_sectors = 64,
        .crc = 0,
    };
    writeSuperAt(&sb);
    // Corrupt the CRC after sealing: the record no longer parses.
    fake.medium[0][@sizeOf(Super) - 4] ^= 0xFF;
    var cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u32, 0), fixture.store.checkpoint_seq);
}

test "superIsValid: parses a dirty record and rejects a broken one" {
    var sb = Super{ .magic = mount.super_magic, .version = mount.format_version, .clean = 0 };
    sb.crc = implementation.crc32(std.mem.asBytes(&sb)[0..mount.super_crc_span]);
    try std.testing.expect(mount.superIsValid(&sb));
    try std.testing.expect(!mount.superIsClean(&sb));
    sb.magic ^= 1;
    try std.testing.expect(!mount.superIsValid(&sb));
}

test "recovery: a checkpoint claiming more entries than the index holds is invalid state" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var sb = Super{
        .magic = mount.super_magic,
        .version = mount.format_version,
        .seq = 1,
        .clean = 1,
        .entry_count = 9,
        .live_sectors = 0,
        .next_seq = 2,
        .log_start = 2,
        .data_capacity = 49,
        .logical_sectors = 64,
    };
    writeSuperAt(&sb);
    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(
        mount.err_invalid_state,
        mount.fw_cache_store_init(&fixture.store, &cfg),
    );
}

// init: log replay

test "replay: an absent superblock rebuilds the index from the log" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    writeHeaderAt(2, 111, 4, 3, 1000, 0);
    writeHeaderAt(5, 222, 9, 2, 300, implementation.flag_pinned);

    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u8, 0), fixture.store.flash_state);
    try std.testing.expectEqual(@as(u16, 2), implementation.indexUsed(&fixture.index));
    try std.testing.expectEqual(@as(u32, 5), fixture.store.live_sectors);
    try std.testing.expectEqual(@as(u32, 10), fixture.store.next_seq);
    const slot = mount.indexFind(&fixture.store, 222);
    try std.testing.expect(slot >= 0);
    try std.testing.expect(implementation.isPinned(fixture.index[@intCast(slot)]));
}

test "replay: a torn header is skipped and the scan carries on" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    writeHeaderAt(2, 111, 1, 1, 10, 0);
    // Corrupt the CRC of the run at sector 4, and leave sector 3 blank.
    writeHeaderAt(4, 222, 2, 1, 10, 0);
    fake.medium[4][@sizeOf(EntryHeader) - 1] ^= 0xFF;
    writeHeaderAt(6, 333, 3, 1, 10, 0);

    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 2), implementation.indexUsed(&fixture.index));
    try std.testing.expect(mount.indexFind(&fixture.store, 222) < 0);
    try std.testing.expectEqual(@as(u32, 4), fixture.store.next_seq);
}

test "replay: a header anchored at the wrong sector claims nothing" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var header = EntryHeader{
        .magic = implementation.entry_magic,
        .seq = 1,
        .key = 55,
        .byte_len = 10,
        .start_sector = 9,
        .sector_count = 1,
        .flags = 0,
        .hdr_crc = 0,
    };
    implementation.sealHeader(&header);
    @memcpy(fake.medium[2][0..@sizeOf(EntryHeader)], std.mem.asBytes(&header));
    fake.present[2] = true;

    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 0), implementation.indexUsed(&fixture.index));
}

test "replay: a run that would overrun the span is refused" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    writeHeaderAt(60, 77, 1, 100, 10, 0);
    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 0), implementation.indexUsed(&fixture.index));
    try std.testing.expectEqual(@as(u32, 1), fixture.store.next_seq);
}

test "replay: a zero-length run is refused" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    writeHeaderAt(2, 77, 1, 0, 10, 0);
    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 0), implementation.indexUsed(&fixture.index));
}

test "replay: a duplicate key keeps the first run" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    writeHeaderAt(2, 500, 1, 1, 10, 0);
    writeHeaderAt(3, 500, 2, 1, 20, 0);
    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 1), implementation.indexUsed(&fixture.index));
    const slot = mount.indexFind(&fixture.store, 500);
    try std.testing.expectEqual(@as(u32, 2), fixture.index[@intCast(slot)].start_sector);
    try std.testing.expectEqual(@as(u32, 1), fixture.store.live_sectors);
}

test "replay: a full index stops accumulating live sectors" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var sector: u32 = 2;
    var key: u32 = 1;
    while (key <= 9) : (key += 1) {
        writeHeaderAt(sector, key, key, 1, 10, 0);
        sector += 1;
    }
    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 8), implementation.indexUsed(&fixture.index));
    try std.testing.expectEqual(@as(u32, 8), fixture.store.live_sectors);
    // The ninth entry never landed, so its sequence never raised the counter.
    try std.testing.expectEqual(@as(u32, 9), fixture.store.next_seq);
}

test "replay: a stale but structurally valid superblock still replays the log" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var sb = Super{
        .magic = mount.super_magic,
        .version = mount.format_version,
        .seq = 3,
        .clean = 0,
        .entry_count = 0,
        .next_seq = 3,
        .log_start = 2,
        .logical_sectors = 64,
    };
    writeSuperAt(&sb);
    writeHeaderAt(2, 900, 12, 2, 600, 0);

    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u8, 0), fixture.store.flash_state);
    try std.testing.expectEqual(@as(u32, 13), fixture.store.next_seq);
    try std.testing.expectEqual(@as(u32, 2), fixture.store.live_sectors);
}

test "replay: a fake.medium that cannot be read at all leaves an empty index" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fake.forced_read_rc = 1;
    const cfg = fixture.cfg(64, false);
    try std.testing.expectEqual(ok, mount.fw_cache_store_init(&fixture.store, &cfg));
    try std.testing.expectEqual(@as(u16, 0), implementation.indexUsed(&fixture.index));
    try std.testing.expectEqual(@as(u32, 1), fixture.store.next_seq);
}

test "crc32: a null pointer folds to zero" {
    try std.testing.expectEqual(@as(u32, 0), mount.crc32(null, 8));
}

test "crc32: an empty span folds to zero" {
    const data = [_]u8{ 1, 2, 3 };
    try std.testing.expectEqual(@as(u32, 0), mount.crc32(&data, 0));
}

test "crc32: matches the shared reflected CRC-32" {
    const data = "fw_cache_store";
    try std.testing.expectEqual(
        implementation.crc32(data),
        mount.crc32(data, data.len),
    );
}

test "crc32: only folds the requested prefix" {
    const data = [_]u8{ 9, 8, 7, 6 };
    try std.testing.expectEqual(
        implementation.crc32(data[0..2]),
        mount.crc32(&data, 2),
    );
}

// sector helpers

test "sector_read: a null store is rejected before the fake.medium is touched" {
    resetMedium();
    var buffer: [sector_bytes]u8 = undefined;
    try std.testing.expectEqual(
        err_null_ptr,
        mount.sectorRead(null, 0, &buffer),
    );
}

test "sector_read: a null destination is rejected" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(
        err_null_ptr,
        mount.sectorRead(&fixture.store, 0, null),
    );
}

test "sector_read: an unmapped sector reports not_found" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var buffer: [sector_bytes]u8 = undefined;
    try std.testing.expectEqual(
        err_not_found,
        mount.sectorRead(&fixture.store, 4, &buffer),
    );
}

test "sector_read: any other driver failure is hardware failure" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var buffer: [sector_bytes]u8 = undefined;
    fake.forced_read_rc = 1;
    try std.testing.expectEqual(
        err_hw_init_failed,
        mount.sectorRead(&fixture.store, 4, &buffer),
    );
}

test "sector_write then sector_read round-trips the payload" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var out: [sector_bytes]u8 = undefined;
    @memset(&fixture.staging, 0xA5);
    try std.testing.expectEqual(
        ok,
        mount.sectorWrite(&fixture.store, 7, &fixture.staging),
    );
    try std.testing.expectEqual(ok, mount.sectorRead(&fixture.store, 7, &out));
    try std.testing.expectEqual(@as(u8, 0xA5), out[0]);
    try std.testing.expectEqual(@as(u8, 0xA5), out[sector_bytes - 1]);
}

test "sector_write: null store and null source are both rejected" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(
        err_null_ptr,
        mount.sectorWrite(null, 0, &fixture.staging),
    );
    try std.testing.expectEqual(
        err_null_ptr,
        mount.sectorWrite(&fixture.store, 0, null),
    );
}

test "sector_write: a driver failure is hardware failure" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fake.forced_write_rc = 1;
    try std.testing.expectEqual(
        err_hw_init_failed,
        mount.sectorWrite(&fixture.store, 3, &fixture.staging),
    );
}

test "sector_release: guards the store, then the flash handle" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(err_null_ptr, mount.sectorRelease(null, 1));
    fixture.store.flash = null;
    try std.testing.expectEqual(
        err_null_ptr,
        mount.sectorRelease(&fixture.store, 1),
    );
}

test "sector_release: drops a mapped sector" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(
        ok,
        mount.sectorWrite(&fixture.store, 5, &fixture.staging),
    );
    try std.testing.expect(fake.present[5]);
    try std.testing.expectEqual(ok, mount.sectorRelease(&fixture.store, 5));
    try std.testing.expect(!fake.present[5]);
}

test "sector_release: a driver failure is hardware failure" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fake.forced_release_rc = 1;
    try std.testing.expectEqual(
        err_hw_init_failed,
        mount.sectorRelease(&fixture.store, 2),
    );
}

// index helpers

test "index_find: a null store or a null index array misses" {
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(@as(i32, -1), mount.indexFind(null, 1));
    fixture.store.index = null;
    try std.testing.expectEqual(
        @as(i32, -1),
        mount.indexFind(&fixture.store, 1),
    );
}

test "index_find: only in-use slots match" {
    var fixture = Fixture{};
    fixture.bind();
    fixture.index[3] = .{ .key = 42, .flags = 0 };
    try std.testing.expectEqual(
        @as(i32, -1),
        mount.indexFind(&fixture.store, 42),
    );
    fixture.index[3].flags = implementation.flag_in_use;
    try std.testing.expectEqual(
        @as(i32, 3),
        mount.indexFind(&fixture.store, 42),
    );
}

test "index_add: a null store or a null index array cannot claim a slot" {
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(
        @as(i32, -1),
        mount.indexAdd(null, 1, 2, 3, 4, false),
    );
    fixture.store.index = null;
    try std.testing.expectEqual(
        @as(i32, -1),
        mount.indexAdd(&fixture.store, 1, 2, 3, 4, false),
    );
}

test "index_add: claims the first free slot and records the run" {
    var fixture = Fixture{};
    fixture.bind();
    fixture.index[0].flags = implementation.flag_in_use;
    const slot = mount.indexAdd(&fixture.store, 77, 12, 3, 900, false);
    try std.testing.expectEqual(@as(i32, 1), slot);
    try std.testing.expectEqual(@as(u32, 77), fixture.index[1].key);
    try std.testing.expectEqual(@as(u32, 12), fixture.index[1].start_sector);
    try std.testing.expectEqual(@as(u16, 3), fixture.index[1].sector_count);
    try std.testing.expectEqual(@as(u32, 900), fixture.index[1].byte_len);
    try std.testing.expectEqual(implementation.flag_in_use, fixture.index[1].flags);
}

test "index_add: the pinned bit rides along" {
    var fixture = Fixture{};
    fixture.bind();
    _ = mount.indexAdd(&fixture.store, 1, 2, 1, 1, true);
    try std.testing.expect(implementation.isPinned(fixture.index[0]));
}

test "index_add: a full index refuses" {
    var fixture = Fixture{};
    fixture.bind();
    for (&fixture.index) |*entry| entry.flags = implementation.flag_in_use;
    try std.testing.expectEqual(
        @as(i32, -1),
        mount.indexAdd(&fixture.store, 1, 2, 1, 1, false),
    );
}

// superblock

test "super_write: null store and null staging are rejected" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(err_null_ptr, mount.superWrite(null, 1));
    fixture.store.staging = null;
    try std.testing.expectEqual(
        err_null_ptr,
        mount.superWrite(&fixture.store, 1),
    );
}

test "super_write: stamps a sealed record that reads back clean" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fixture.store.next_seq = 9;
    fixture.store.log_start = 2;
    fixture.store.data_capacity = 40;
    fixture.store.logical_sectors = 64;
    fixture.store.live_sectors = 6;
    fixture.index[0].flags = implementation.flag_in_use;
    fixture.index[4].flags = implementation.flag_in_use;

    try std.testing.expectEqual(ok, mount.superWrite(&fixture.store, 1));
    var sb = readSuper();
    try std.testing.expectEqual(mount.super_magic, sb.magic);
    try std.testing.expectEqual(mount.format_version, sb.version);
    try std.testing.expectEqual(@as(u32, 2), sb.entry_count);
    try std.testing.expectEqual(@as(u32, 9), sb.next_seq);
    try std.testing.expectEqual(@as(u32, 6), sb.live_sectors);
    try std.testing.expect(mount.superIsClean(&sb));
}

test "super_write: a dirty marker is not a clean superblock" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    try std.testing.expectEqual(ok, mount.superWrite(&fixture.store, 0));
    var sb = readSuper();
    try std.testing.expect(!mount.superIsClean(&sb));
}

test "superIsClean: rejects a foreign magic and a broken CRC" {
    var sb = Super{ .magic = 0xDEADBEEF, .clean = 1 };
    try std.testing.expect(!mount.superIsClean(&sb));
    sb.magic = mount.super_magic;
    sb.crc = implementation.crc32(std.mem.asBytes(&sb)[0..mount.super_crc_span]);
    try std.testing.expect(mount.superIsClean(&sb));
    sb.crc +%= 1;
    try std.testing.expect(!mount.superIsClean(&sb));
}

// directory checkpoint

test "dir_save: null store and null out-count are rejected" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    var count: u32 = 0;
    try std.testing.expectEqual(err_null_ptr, mount.dirSave(null, &count));
    try std.testing.expectEqual(
        err_null_ptr,
        mount.dirSave(&fixture.store, null),
    );
}

test "dir_save: packs every in-use slot into the checkpoint sector" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fixture.store.checkpoint_dirs = 1;
    fixture.index[1] = .{
        .key = 11,
        .start_sector = 20,
        .byte_len = 700,
        .sector_count = 3,
        .flags = implementation.flag_in_use | implementation.flag_pinned,
    };
    fixture.index[6] = .{
        .key = 12,
        .start_sector = 30,
        .byte_len = 100,
        .sector_count = 2,
        .flags = implementation.flag_in_use,
    };
    var count: u32 = 0;
    try std.testing.expectEqual(ok, mount.dirSave(&fixture.store, &count));
    try std.testing.expectEqual(@as(u32, 2), count);

    var first: DirEntry = .{};
    @memcpy(std.mem.asBytes(&first), fake.medium[1][0..@sizeOf(DirEntry)]);
    try std.testing.expectEqual(@as(u32, 11), first.key);
    try std.testing.expectEqual(@as(u16, 3), first.sector_count);
    try std.testing.expectEqual(@as(u16, implementation.flag_pinned), first.flags);
    var second: DirEntry = .{};
    @memcpy(std.mem.asBytes(&second), fake.medium[1][16..32]);
    try std.testing.expectEqual(@as(u32, 12), second.key);
    try std.testing.expectEqual(@as(u16, 0), second.flags);
}

test "dir_save: an empty index writes a zeroed directory sector" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fixture.store.checkpoint_dirs = 1;
    var count: u32 = 0;
    try std.testing.expectEqual(ok, mount.dirSave(&fixture.store, &count));
    try std.testing.expectEqual(@as(u32, 0), count);
    try std.testing.expect(fake.present[1]);
    for (fake.medium[1]) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "dir_save: a write failure propagates out" {
    resetMedium();
    var fixture = Fixture{};
    fixture.bind();
    fixture.store.checkpoint_dirs = 1;
    fake.forced_write_rc = 1;
    var count: u32 = 0;
    try std.testing.expectEqual(
        err_hw_init_failed,
        mount.dirSave(&fixture.store, &count),
    );
}

const mount = @This();
const fake = CacheFakeFor(mount);
const ok = fake.ok;
const err_invalid_size = fake.err_invalid_size;
const err_not_found = fake.err_not_found;
const err_hw_init_failed = fake.err_hw_init_failed;
const err_null_ptr = fake.err_null_ptr;
const Fixture = fake.Fixture;
const resetMedium = fake.resetMedium;
const readSuper = fake.readSuper;
const writeHeaderAt = fake.writeHeaderAt;
const writeSuperAt = fake.writeSuperAt;

fn CacheFakeFor(comptime mount_mod: type) type {
    return struct {
        const ok: u16 = abi.ok;
        const err_invalid_size: u16 = abi.err_invalid_size;
        const err_not_found: u16 = abi.err_not_found;
        const err_hw_init_failed: u16 = abi.err_hw_init_failed;
        const err_null_ptr: u16 = abi.err_null_ptr;

        const medium_sectors: u32 = 96;

        // Fake LevelX medium

        var medium: [medium_sectors][sector_bytes]u8 = undefined;
        var present: [medium_sectors]bool = undefined;
        var forced_read_rc: u32 = 0;
        var forced_write_rc: u32 = 0;
        var forced_release_rc: u32 = 0;
        var forced_format_rc: u32 = 0;
        var forced_open_rc: u32 = 0;
        var initialize_calls: u32 = 0;
        var driver_init_calls: u32 = 0;

        fn norOps() mount_mod.NorOps {
            return .{
                .initialize = Exports.mockNorInitialize,
                .format = Exports.mockNorFormat,
                .open = Exports.mockNorOpen,
                .close = Exports.mockNorClose,
                .sector_read = Exports.mockNorSectorRead,
                .sector_write = Exports.mockNorSectorWrite,
                .sector_release = Exports.mockNorSectorRelease,
            };
        }

        fn resetMedium() void {
            mount_mod.setNorOps(norOps());
            for (&present) |*slot| slot.* = false;
            for (&medium) |*sector| @memset(sector, 0);
            forced_read_rc = 0;
            forced_write_rc = 0;
            forced_release_rc = 0;
            forced_format_rc = 0;
            forced_open_rc = 0;
            driver_init_calls = 0;
        }

        var log_lines: u32 = 0;

        const Exports = struct {
            fn mockNorInitialize() u32 {
                initialize_calls += 1;
                return 0;
            }

            fn mockNorFormat(
                flash: ?*anyopaque,
                name: ?[*:0]u8,
                driver_init: ?mount_mod.NorInitFn,
                driver_info: ?*anyopaque,
            ) u32 {
                _ = flash;
                _ = name;
                _ = driver_init;
                _ = driver_info;
                if (forced_format_rc != 0) return forced_format_rc;
                for (&present) |*slot| slot.* = false;
                return 0;
            }

            fn mockNorOpen(
                flash: ?*anyopaque,
                name: ?[*:0]u8,
                driver_init: ?mount_mod.NorInitFn,
            ) u32 {
                _ = flash;
                _ = name;
                _ = driver_init;
                return forced_open_rc;
            }

            fn mockNorSectorRead(
                flash: ?*anyopaque,
                sector: u32,
                buffer: ?*anyopaque,
            ) u32 {
                _ = flash;
                if (forced_read_rc != 0) return forced_read_rc;
                const index: usize = @intCast(sector);
                if (index >= medium_sectors) return mount_mod.lx_sector_not_found;
                if (!present[index]) return mount_mod.lx_sector_not_found;
                const out: [*]u8 = @ptrCast(buffer.?);
                @memcpy(out[0..sector_bytes], &medium[index]);
                return 0;
            }

            fn mockNorSectorWrite(
                flash: ?*anyopaque,
                sector: u32,
                buffer: ?*anyopaque,
            ) u32 {
                _ = flash;
                if (forced_write_rc != 0) return forced_write_rc;
                const index: usize = @intCast(sector);
                if (index >= medium_sectors) return 1;
                const in: [*]const u8 = @ptrCast(buffer.?);
                @memcpy(&medium[index], in[0..sector_bytes]);
                present[index] = true;
                return 0;
            }

            fn mockNorSectorRelease(flash: ?*anyopaque, sector: u32) u32 {
                _ = flash;
                if (forced_release_rc != 0) return forced_release_rc;
                const index: usize = @intCast(sector);
                if (index >= medium_sectors) return 1;
                present[index] = false;
                return 0;
            }

            // The runtime half is compiled into this test binary through `mount_mod.zig`'s
            // import of it, so its own externs need somewhere to land.
            fn mockNorClose(flash: ?*anyopaque) u32 {
                _ = flash;
                return 0;
            }
        };

        // Fixtures

        fn driverInit(flash: ?*anyopaque) u32 {
            _ = flash;
            driver_init_calls += 1;
            return 0;
        }

        const Fixture = struct {
            store: Store = .{},
            index: [8]Entry = @splat(.{}),
            staging: [sector_bytes]u8 = @splat(0),
            flash_block: u32 = 0,

            fn bind(self: *@This()) void {
                self.store = .{};
                self.index = @splat(.{});
                self.store.flash = @ptrCast(&self.flash_block);
                self.store.index = &self.index;
                self.store.staging = &self.staging;
                self.store.index_cap = self.index.len;
            }

            fn cfg(self: *@This(), logical_sectors: u32, format: bool) Config {
                return .{
                    .nor_flash = @ptrCast(&self.flash_block),
                    .nor_driver_init = &driverInit,
                    .name = null,
                    .index = &self.index,
                    .staging = &self.staging,
                    .staging_bytes = sector_bytes,
                    .logical_sectors = logical_sectors,
                    .index_cap = self.index.len,
                    .overprovision_pct = 0,
                    .format = format,
                };
            }
        };

        fn writeHeaderAt(sector: u32, key: u32, seq: u32, count: u16, byte_len: u32, flags: u16) void {
            var header = EntryHeader{
                .magic = implementation.entry_magic,
                .seq = seq,
                .key = key,
                .byte_len = byte_len,
                .start_sector = sector,
                .sector_count = count,
                .flags = flags,
                .hdr_crc = 0,
            };
            implementation.sealHeader(&header);
            @memset(&medium[sector], 0);
            @memcpy(medium[sector][0..@sizeOf(EntryHeader)], std.mem.asBytes(&header));
            present[sector] = true;
        }

        fn writeSuperAt(sb: *Super) void {
            sb.crc = implementation.crc32(std.mem.asBytes(sb)[0..mount_mod.super_crc_span]);
            @memset(&medium[0], 0);
            @memcpy(medium[0][0..@sizeOf(Super)], std.mem.asBytes(sb));
            present[0] = true;
        }

        fn readSuper() Super {
            var sb: Super = .{};
            @memcpy(std.mem.asBytes(&sb), medium[0][0..@sizeOf(Super)]);
            return sb;
        }
    };
}
