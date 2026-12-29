//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-flash NOR block header and slot metadata layout, geometry helpers, and
//! little-endian encode/decode routines shared by `nor.zig`.

const types = @import("types.zig");

pub const nor_magic: u32 = 0x4C58_4E52; // "LXNR"
pub const nor_version: u16 = 1;
pub const block_header_bytes: usize = 32;
pub const slot_meta_bytes: usize = 48;
pub const slot_spare_bytes: usize = 16;

pub const header_commit_marker: u32 = 0xA55A_0001;
pub const slot_state_free: u32 = 0xFFFF_FFFF;
pub const slot_state_writing: u32 = 0xFFFF_0000;
pub const slot_commit_uncommitted: u32 = 0xFFFF_FFFF;
pub const slot_commit_valid: u32 = 0xFFFF_5A5A;
pub const slot_commit_tombstone: u32 = 0xFFFF_A500;
pub const slot_commit_obsolete: u32 = 0x0000_0000;

pub const meta_flag_has_ecc: u32 = 0x0000_0001;
pub const invalid_block: u32 = 0xFFFF_FFFF;
pub const invalid_slot: u16 = 0xFFFF;

/// Low-level NOR flash driver interface.
pub const NorDriver = struct {
    ctx: ?*anyopaque = null,
    readFn: *const fn (ctx: ?*anyopaque, byte_offset: u64, dst: []u8) types.Error!void,
    programFn: *const fn (ctx: ?*anyopaque, byte_offset: u64, src: []const u8) types.Error!void,
    eraseBlockFn: *const fn (ctx: ?*anyopaque, block: u32) types.Error!void,
    verifyErasedFn: ?*const fn (ctx: ?*anyopaque, block: u32) types.Error!bool = null,

    pub fn read(self: NorDriver, byte_offset: u64, dst: []u8) types.Error!void {
        return self.readFn(self.ctx, byte_offset, dst);
    }

    pub fn program(self: NorDriver, byte_offset: u64, src: []const u8) types.Error!void {
        return self.programFn(self.ctx, byte_offset, src);
    }

    pub fn eraseBlock(self: NorDriver, block: u32) types.Error!void {
        return self.eraseBlockFn(self.ctx, block);
    }
};

/// Caller-owned RAM entry for the sector-mapping table or bounded sector cache.
pub const SectorCacheEntry = struct {
    logical_sector: u32 = 0,
    block: u32 = invalid_block,
    slot: ?u16 = null,
    valid: bool = false,
    present: bool = false,
};

pub const BlockHeader = struct {
    erase_count: u32,
    block_gen: u32,
    sector_size: u16,
    slots_per_block: u16,
};

pub const SlotMeta = struct {
    state_writing: u32,
    logical_sector: u32,
    seq: u64,
    data_crc32: u32,
    flags: u32,
    spare: [slot_spare_bytes]u8,
    meta_crc32: u32,
    state_commit: u32,

    pub fn isMetaCrcValid(self: *const SlotMeta, raw: *const [slot_meta_bytes]u8) bool {
        return types.crc32(raw[4..40]) == self.meta_crc32;
    }

    pub fn isFree(self: *const SlotMeta) bool {
        return self.state_writing == slot_state_free and self.state_commit == slot_commit_uncommitted;
    }
};

/// Compute the maximum number of data slots per erase block for a NOR geometry.
pub fn computeSlotsPerBlock(block_size: u32, sector_size: u16) u16 {
    const min_block: u32 = @as(u32, block_header_bytes) + @as(u32, slot_meta_bytes) + @as(u32, sector_size);
    if (sector_size == 0 or block_size < min_block) return 0;
    const per_slot: u32 = @as(u32, sector_size) + @as(u32, slot_meta_bytes);
    const avail: u32 = block_size - @as(u32, block_header_bytes);
    const max_s: u32 = avail / per_slot;
    if (max_s > 0xFFFE) return 0xFFFE;
    return @intCast(max_s);
}

/// Compute the provably deadlock-free usable logical sector capacity.
pub fn computeMaxUsableSectors(total_blocks: u32, spare_blocks: u32, slots_per_block: u16) u32 {
    if (slots_per_block < 2 or spare_blocks == 0 or total_blocks <= spare_blocks) return 0;
    const data_blocks = total_blocks - spare_blocks;
    const raw_cap: u64 = @as(u64, data_blocks) * @as(u64, slots_per_block);
    const cap: u64 = if (spare_blocks == 1) (raw_cap -| 1) else raw_cap;
    if (cap > 0xFFFF_FFFE) return 0xFFFF_FFFE;
    return @intCast(cap);
}

pub fn decodeBlockHeader(
    raw: *const [block_header_bytes]u8,
    expected_sector_size: u16,
    expected_slots: u16,
) ?BlockHeader {
    if (types.readU32Le(raw[0..4]) != nor_magic) return null;
    if (types.readU16Le(raw[4..6]) != nor_version) return null;
    if (types.readU32Le(raw[28..32]) != header_commit_marker) return null;

    const expected_crc = types.readU32Le(raw[24..28]);
    if (types.crc32(raw[0..24]) != expected_crc) return null;

    const sec_sz = types.readU16Le(raw[16..18]);
    const slots = types.readU16Le(raw[18..20]);
    if (sec_sz != expected_sector_size or slots != expected_slots) return null;

    return .{
        .erase_count = types.readU32Le(raw[8..12]),
        .block_gen = types.readU32Le(raw[12..16]),
        .sector_size = sec_sz,
        .slots_per_block = slots,
    };
}

pub fn encodeBlockHeaderBody(
    out: *[28]u8,
    erase_count: u32,
    block_gen: u32,
    sector_size: u16,
    slots_per_block: u16,
) void {
    @memset(out, 0xFF);
    types.writeU32Le(out[0..4], nor_magic);
    types.writeU16Le(out[4..6], nor_version);
    types.writeU16Le(out[6..8], 0xFFFF);
    types.writeU32Le(out[8..12], erase_count);
    types.writeU32Le(out[12..16], block_gen);
    types.writeU16Le(out[16..18], sector_size);
    types.writeU16Le(out[18..20], slots_per_block);
    types.writeU32Le(out[20..24], 0xFFFF_FFFF);
    types.writeU32Le(out[24..28], types.crc32(out[0..24]));
}

pub fn decodeSlotMeta(raw: *const [slot_meta_bytes]u8) SlotMeta {
    var meta: SlotMeta = .{
        .state_writing = types.readU32Le(raw[0..4]),
        .logical_sector = types.readU32Le(raw[4..8]),
        .seq = types.readU64Le(raw[8..16]),
        .data_crc32 = types.readU32Le(raw[16..20]),
        .flags = types.readU32Le(raw[20..24]),
        .spare = undefined,
        .meta_crc32 = types.readU32Le(raw[40..44]),
        .state_commit = types.readU32Le(raw[44..48]),
    };
    @memcpy(&meta.spare, raw[24..40]);
    return meta;
}

pub fn encodeSlotMetaBody(
    out: *[40]u8,
    lba: u32,
    seq: u64,
    data_crc: u32,
    flags: u32,
    spare: *const [slot_spare_bytes]u8,
) void {
    @memset(out, 0xFF);
    types.writeU32Le(out[0..4], lba);
    types.writeU64Le(out[4..12], seq);
    types.writeU32Le(out[12..16], data_crc);
    types.writeU32Le(out[16..20], flags);
    @memcpy(out[20..36], spare);
    types.writeU32Le(out[36..40], types.crc32(out[0..36]));
}
