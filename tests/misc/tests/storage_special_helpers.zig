// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig storage, LevelX, VFS, and cache-store test helpers for `tests/misc/tests/`.

const fw_core = @import("fw_core");
const err = fw_core.err;
const fw_if_api = @import("fw_if_api");
const if_ra8_vfs = @import("if_ra8_vfs");
const fw_fs = @import("fw_fs");
const ra8_io = @import("ra8_io");
const fw_mem = @import("fw_mem");
const wl_nor = @import("ra8_wear_level_nor");
const lx_fs = @import("ra8_lx_fs_backend");
const fw_cache_store = @import("fw_cache_store");
const lx_ram = @import("lx_nor_fake_ram");

pub const MaxAlign = u128;
pub const Ra8Err = err.Err;
pub const ok = err.ok;
pub const fail = err.fail;
pub const no_mem = err.no_mem;
pub const invalid_arg = err.invalid_arg;
pub const invalid_state = err.invalid_state;
pub const invalid_size = err.invalid_size;
pub const not_found = err.not_found;
pub const not_supported = err.not_supported;
pub const timeout = err.timeout;
pub const busy = err.busy;
pub const exists = err.exists;
pub const not_initialized = err.not_initialized;
pub const access_denied = err.access_denied;
pub const hw_init_failed = err.hw_init_failed;
pub const out_of_range = err.out_of_range;
pub const null_ptr = err.null_ptr;

pub const ra8_log_set_byte_sink = fw_core.log.setByteSink;

// ---- fw_if_api.fs & if_ra8_vfs --------------------------------------------
pub const FwFs = fw_if_api.fs.Fs;
pub const FwFsCaps = fw_if_api.err.Caps;
pub const FwFsFile = fw_if_api.fs.File;
pub const FwFsDir = fw_if_api.fs.Dir;
pub const FwFsDirent = fw_if_api.err.Dirent;
pub const FwFsDirentValue = fw_if_api.err.DirentValue;
pub const FwFsStat = fw_if_api.err.Stat;
pub const FwFsSpace = fw_if_api.err.Space;
pub const FwFsTransaction = fw_if_api.fs.Transaction;
pub const FwFsRa8VfsCfg = if_ra8_vfs.Config;
pub const FwFsRa8VfsState = if_ra8_vfs.State;

pub const fw_fs_node_file = fw_if_api.err.node_file;
pub const fw_fs_node_directory = fw_if_api.err.node_directory;
pub const fw_fs_open_read = fw_if_api.err.open_read;
pub const fw_fs_open_write_truncate = fw_if_api.err.open_write_truncate;
pub const fw_fs_open_create_new = fw_if_api.err.open_create_new;
pub const fw_fs_txn_create_new = fw_if_api.err.txn_create_new;
pub const fw_fs_cap_namespace = fw_if_api.err.cap_namespace;
pub const fw_fs_cap_stream = fw_if_api.err.cap_stream;
pub const fw_fs_cap_atomic_replace = fw_if_api.err.cap_atomic_replace;
pub const fw_fs_cap_durable_file_sync = fw_if_api.err.cap_durable_file_sync;
pub const fw_fs_cap_durable_directory_sync = fw_if_api.err.cap_durable_directory_sync;
pub const fw_fs_cap_transactions = fw_if_api.err.cap_transactions;
pub const fw_fs_cap_symlinks = fw_if_api.err.cap_symlinks;

pub const fw_fs_get_caps = fw_if_api.fs.fw_fs_get_caps;
pub const fw_fs_stat = fw_if_api.fs.fw_fs_stat;
pub fn fw_fs_listdir(
    names: anytype,
    path: anytype,
    max_entries: u32,
    cb: anytype,
    ctx: ?*anyopaque,
    out_count: ?*u32,
    out_complete: anytype,
) Ra8Err {
    if (@TypeOf(out_complete) == *bool or @TypeOf(out_complete) == ?*bool) {
        var flag: u8 = 0;
        const opt: ?*bool = out_complete;
        const rc = fw_if_api.fs.fw_fs_listdir(names, path, max_entries, cb, ctx, out_count, if (opt != null) &flag else null);
        if (opt) |dst| dst.* = flag != 0;
        return rc;
    }
    return fw_if_api.fs.fw_fs_listdir(names, path, max_entries, cb, ctx, out_count, out_complete);
}
pub const fw_fs_mkdir = fw_if_api.fs.fw_fs_mkdir;
pub const fw_fs_unlink = fw_if_api.fs.fw_fs_unlink;
pub const fw_fs_rmdir = fw_if_api.fs.fw_fs_rmdir;
pub const fw_fs_space = fw_if_api.fs.fw_fs_space;
pub const fw_fs_dir_open = fw_if_api.fs.fw_fs_dir_open;
pub fn fw_fs_dir_next(cursor: ?*FwFsDir, out_entry: ?*FwFsDirentValue, out_present: ?*bool) Ra8Err {
    var flag: u8 = 0;
    const rc = fw_if_api.fs.fw_fs_dir_next(cursor, out_entry, if (out_present != null) &flag else null);
    if (out_present) |dst| dst.* = flag != 0;
    return rc;
}
pub const fw_fs_dir_close = fw_if_api.fs.fw_fs_dir_close;
pub const fw_fs_open = fw_if_api.fs.fw_fs_open;
pub const fw_fs_read = fw_if_api.fs.fw_fs_read;
pub const fw_fs_write = fw_if_api.fs.fw_fs_write;
pub const fw_fs_tell = fw_if_api.fs.fw_fs_tell;
pub const fw_fs_file_size = fw_if_api.fs.fw_fs_file_size;
pub const fw_fs_close = fw_if_api.fs.fw_fs_close;
pub const fw_fs_transaction_begin = fw_if_api.fs.fw_fs_transaction_begin;
pub const fw_fs_transaction_write = fw_if_api.fs.fw_fs_transaction_write;
pub const fw_fs_transaction_validate = fw_if_api.fs.fw_fs_transaction_validate;
pub fn fw_fs_transaction_commit(txn: ?*FwFsTransaction, out_published: ?*bool) Ra8Err {
    var flag: u8 = 0;
    const rc = fw_if_api.fs.fw_fs_transaction_commit(txn, if (out_published != null) &flag else null);
    if (out_published) |dst| dst.* = flag != 0;
    return rc;
}
pub const fw_fs_transaction_abort = fw_if_api.fs.fw_fs_transaction_abort;
pub fn fw_fs_ra8_vfs_init(out: ?*FwFs, state: ?*FwFsRa8VfsState, cfg: ?*const FwFsRa8VfsCfg) Ra8Err {
    return if_ra8_vfs.fw_fs_ra8_vfs_init(@ptrCast(out), state, cfg);
}

// ---- fw_fs & ra8_io --------------------------------------------------------
pub const Ra8FsBackend = fw_fs.Backend;
pub const Ra8FsFormatOpts = fw_fs.FormatOpts;
pub const Ra8FsMount = fw_fs.Mount;
pub const Ra8FsFile = fw_fs.File;
pub const Ra8FsStat = fw_fs.Stat;
pub const ra8_fs_type_fat12 = fw_fs.fs_type_fat12;
pub const ra8_fs_mode_read = fw_fs.mode_read;
pub const ra8_fs_format = fw_fs.abi.ra8_fs_format;
pub const ra8_fs_mount = fw_fs.abi.ra8_fs_mount;
pub const ra8_fs_unmount = fw_fs.abi.ra8_fs_unmount;
pub const ra8_fs_open = fw_fs.abi.ra8_fs_open;
pub const ra8_fs_close = fw_fs.abi.ra8_fs_close;
pub const ra8_fs_read = fw_fs.abi.ra8_fs_read;
pub const ra8_fs_write_file = fw_fs.abi.ra8_fs_write_file;
pub const ra8_fs_stat = fw_fs.abi.ra8_fs_stat;
pub const ra8_fs_unlink = fw_fs.abi.ra8_fs_unlink;
pub const ra8_fs_listdir = fw_fs.abi.ra8_fs_listdir;

pub const ra8_io_block_size_bytes: usize = ra8_io.block_bytes;
pub const Ra8IoBlockdev = ra8_io.Blockdev;
pub const Ra8IoBlockdevRamState = ra8_io.BlockdevRamState;
pub const ra8_io_blockdev_ram_init = ra8_io.abi.ra8_io_blockdev_ram_init;
pub const ra8_io_blockdev_as_fs_backend = ra8_io.abi.ra8_io_blockdev_as_fs_backend;
pub const ra8_io_vfs_init = ra8_io.abi.ra8_io_vfs_init;
pub const ra8_io_vfs_mount = ra8_io.abi.ra8_io_vfs_mount;
pub const ra8_io_vfs_unmount = ra8_io.abi.ra8_io_vfs_unmount;

// ---- LevelX & lx_fs_backend & lx_nor_fake_ram ------------------------------
pub const UINT = c_uint;
pub const LX_SUCCESS: UINT = 0;
pub const LX_NOR_FLASH = wl_nor.LX_NOR_FLASH;
pub const lx_nor_flash_initialize = wl_nor.fw_wl_nor_initialize;
pub const lx_nor_flash_format = wl_nor.fw_wl_nor_format;
pub const lx_nor_flash_open = wl_nor.fw_wl_nor_open;
pub const lx_nor_flash_close = wl_nor.fw_wl_nor_close;
pub const lx_nor_fake_ram_init = lx_ram.lx_nor_fake_ram_init;
pub const lx_nor_fake_ram_wipe = lx_ram.lx_nor_fake_ram_wipe;
pub const lx_nor_fake_ram_fail_writes = lx_ram.lx_nor_fake_ram_fail_writes;
pub fn lx_fs_backend_bind(nor_flash: ?*LX_NOR_FLASH, out: ?*Ra8FsBackend) Ra8Err {
    return lx_fs.lx_fs_backend_bind(nor_flash, @ptrCast(out));
}

// ---- fw_cache_store & fw_mem.vsource ---------------------------------------
pub const FwCacheStoreEntry = fw_cache_store.Entry;
pub const FwCacheStoreReader = fw_cache_store.Reader;
pub const FwCacheStoreCfg = fw_cache_store.Config;
pub const FwCacheStore = fw_cache_store.Store;
pub const Ra8CsSuper = fw_cache_store.Super;
pub const Ra8CsEntryHdr = fw_cache_store.EntryHeader;

pub const fw_cache_store_init = fw_cache_store.fw_cache_store_init;
pub const fw_cache_store_put = fw_cache_store.fw_cache_store_put;
pub const fw_cache_store_get = fw_cache_store.fw_cache_store_get;
pub fn fw_cache_store_read(ctx: ?*anyopaque, offset: u64, dst: [*]u8, len: u32) callconv(.c) Ra8Err {
    return fw_cache_store.fw_cache_store_read(ctx, offset, dst, len);
}
pub const fw_cache_store_evict = fw_cache_store.fw_cache_store_evict;
pub const fw_cache_store_pin = fw_cache_store.fw_cache_store_pin;
pub const fw_cache_store_sync = fw_cache_store.fw_cache_store_sync;
pub const fw_cache_store_close = fw_cache_store.fw_cache_store_close;
pub const cacheStoreCrc32 = fw_cache_store.crc32;
pub const cacheStoreSectorRead = fw_cache_store.sectorRead;
pub const cacheStoreSectorWrite = fw_cache_store.sectorWrite;
pub const cacheStoreSectorRelease = fw_cache_store.sectorRelease;
pub const cacheStoreIndexFind = fw_cache_store.indexFind;
pub const cacheStoreIndexAdd = fw_cache_store.indexAdd;

pub const Ra8Vsource = fw_mem.vsource.Registry;
pub const Ra8VsourceObj = fw_mem.vsource.Obj;
pub fn ra8_vsource_init(vs: *Ra8Vsource, table: [*]Ra8VsourceObj, cap: u16) Ra8Err {
    return fw_mem.vsource.init(vs, table[0..cap]).code();
}
pub fn ra8_vsource_add_paged(vs: *Ra8Vsource, read_fn: fw_mem.vsource.ReadFn, ctx: ?*anyopaque, base: u64, size_bytes: u64, out_id: *u32) Ra8Err {
    return fw_mem.vsource.addPaged(vs, read_fn, ctx, base, size_bytes, out_id).code();
}
pub fn ra8_vsource_loader(ctx: ?*anyopaque, obj_id: u32, page_idx: u32, dst: ?[*]u8, page_bytes: u32) callconv(.c) Ra8Err {
    const vs: *const Ra8Vsource = @ptrCast(@alignCast(ctx orelse return null_ptr));
    const out = dst orelse return null_ptr;
    return fw_mem.vsource.load(vs, obj_id, page_idx, out[0..page_bytes]).code();
}

pub const ra8_cache_store_overprov_pct: u32 = 20;
pub const ra8_cs_super_magic: u32 = 0x5243_5331;
pub const ra8_cs_entry_magic: u32 = 0x5243_5345;
pub const ra8_cs_format_version: u32 = 1;
pub const ra8_cs_dirty: u32 = 0;
pub const ra8_cs_clean: u32 = 1;
pub const cs_seed_roundtrip: u8 = 7;
pub const cs_seed_vsource: u8 = 33;
pub const cs_seed_evict_reuse: u8 = 9;
pub const cs_seed_pinned: u8 = 5;
pub const cs_seed_checkpoint_a: u8 = 11;
pub const cs_seed_checkpoint_b: u8 = 22;
pub const cs_seed_replay_a: u8 = 44;
pub const cs_seed_replay_b: u8 = 55;
pub const cs_seed_post_replay: u8 = 66;
pub const cs_seed_torn_tail: u8 = 0x5A;
pub const cs_seed_evicted_before_crash: u8 = 12;
pub const cs_seed_survives_crash: u8 = 34;
pub const cs_seed_bad_header_scan: u8 = 21;
pub const cs_seed_corrupt_super_base: u8 = 70;
pub const cs_plant_sector_bad_start: u16 = 20;
pub const cs_plant_sector_zero_count: u16 = 22;
pub const cs_plant_sector_overrun: u16 = 24;
pub const cs_plant_sector_bad_crc: u16 = 26;
pub const cs_plant_start_mismatch: u16 = 999;
pub const cs_plant_count_past_media: u16 = 60000;
pub const cs_bytes_index_filler: u16 = 100;
pub const cs_bytes_sub_sector: u16 = 300;
pub const cs_bytes_post_replay: u16 = 400;
pub const cs_bytes_survives_crash: u16 = 500;
pub const cs_bytes_two_sector: u16 = 600;
pub const cs_bytes_entry_a: u16 = 700;
pub const cs_bytes_replay_b: u16 = 900;
pub const cs_bytes_evict_reuse: u16 = 1000;
pub const cs_bytes_checkpoint_b: u16 = 1300;
pub const cs_bytes_three_sector: u16 = 1500;
pub const cs_bytes_budget_hog: u16 = 24000;
pub const cs_tail_frame_payload_bytes: u16 = 476;
pub const cs_key_budget_base: u16 = 2000;
pub const cs_budget_put_attempts: u16 = 20;
pub const cs_plant_key_base: u32 = 0xDEAD_0000;
pub const cs_super_crc_corrupt: u32 = 0xDEAD_BEEF;
pub const cs_super_magic_corrupt: u32 = 0x0BAD_C0DE;
pub const cs_hdr_crc_corrupt: u32 = 0x1234_ABCD;
pub const cs_overprovision_pct_rejected: u8 = 99;
pub const t_index_cap: u32 = 16;
pub const t_logical: u32 = 200;
pub const t_sector_bytes: u32 = 512;
pub const t_key_a: u32 = 0xA1A1_A1A1;
pub const t_key_b: u32 = 0xB2B2_B2B2;
pub const t_key_c: u32 = 0xC3C3_C3C3;
pub const t_flash_pool: u32 = 40;
