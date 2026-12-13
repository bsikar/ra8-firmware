//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig API root for `ra8_zig_levelx`: first-party freestanding
//! NOR/NAND flash wear-leveling block storage (`RA8FW-1611`).

pub const types = @import("types.zig");
pub const bbt = @import("bbt.zig");
pub const wear = @import("wear.zig");
pub const nor = @import("nor.zig");
pub const nand = @import("nand.zig");
pub const adapter = @import("lx_adapter.zig");

pub const Error = types.Error;
pub const EccHook = types.EccHook;
pub const EccResult = types.EccResult;
pub const EccStatus = types.EccStatus;
pub const SoftwareEcc = types.SoftwareEcc;
pub const WearStats = types.WearStats;

pub const BadBlockTable = bbt.BadBlockTable;
pub const BlockHealth = bbt.BlockHealth;
pub const BlockUsage = wear.BlockUsage;

pub const NorStore = nor.NorStore;
pub const NorDriver = nor.NorDriver;
pub const NorConfig = nor.NorConfig;
pub const NorBuffers = nor.NorBuffers;
pub const NorBlockMeta = nor.NorBlockMeta;
pub const SectorCacheEntry = nor.SectorCacheEntry;

pub const NandStore = nand.NandStore;
pub const NandDriver = nand.NandDriver;
pub const NandConfig = nand.NandConfig;
pub const NandBuffers = nand.NandBuffers;

pub const BlockBackend = adapter.BlockBackend;
pub const Capacity = adapter.Capacity;
