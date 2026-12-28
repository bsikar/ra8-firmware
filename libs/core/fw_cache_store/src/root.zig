//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig root module for `fw_cache_store` (zero `export fn` / `extern fn` emissions).

pub const implementation = @import("internal/root.zig");
pub const store = @import("fw_cache_store.zig");
pub const mount = @import("mount.zig");

pub const Entry = store.Entry;
pub const EntryHeader = store.EntryHeader;
pub const Store = store.Store;
pub const Reader = store.Reader;
pub const Config = mount.Config;
pub const Super = mount.Super;
pub const DirEntry = mount.DirEntry;
pub const NorInitFn = mount.NorInitFn;
pub const NorOps = mount.NorOps;
pub const MountOps = store.MountOps;

pub const fw_cache_store_init = mount.fw_cache_store_init;
pub const fw_cache_store_put = store.fw_cache_store_put;
pub const fw_cache_store_get = store.fw_cache_store_get;
pub const fw_cache_store_read = store.fw_cache_store_read;
pub const fw_cache_store_evict = store.fw_cache_store_evict;
pub const fw_cache_store_pin = store.fw_cache_store_pin;
pub const fw_cache_store_sync = store.fw_cache_store_sync;
pub const fw_cache_store_close = store.fw_cache_store_close;

pub const crc32 = mount.crc32;
pub const sectorRead = mount.sectorRead;
pub const sectorWrite = mount.sectorWrite;
pub const sectorRelease = mount.sectorRelease;
pub const indexFind = mount.indexFind;
pub const indexAdd = mount.indexAdd;
pub const superWrite = mount.superWrite;
pub const dirSave = mount.dirSave;

// Compatibility aliases for untouched `tests/support/zig/special_host_api.zig`:
pub const priv_cache_store_crc32 = mount.crc32;
pub const priv_cache_store_sector_read = mount.sectorRead;
pub const priv_cache_store_sector_write = mount.sectorWrite;
pub const priv_cache_store_sector_release = mount.sectorRelease;
pub const priv_cache_store_index_find = mount.indexFind;
pub const priv_cache_store_index_add = mount.indexAdd;
