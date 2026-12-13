//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-flash NAND OOB/spare metadata and persistent BBT anchor codecs
//! shared by `nand.zig`.

const types = @import("types.zig");
const bbt_mod = @import("bbt.zig");

const Error = types.Error;
const EccHook = types.EccHook;
const BadBlockTable = bbt_mod.BadBlockTable;

pub const nand_anchor_magic: u32 = 0x4C58_4E42; // "LXNB"
pub const nand_anchor_version: u16 = 1;
pub const nand_anchor_header_bytes: usize = 32;

pub const oob_magic_mask: u8 = 0xF0;
pub const oob_magic_val: u8 = 0xA0;
pub const oob_flag_populated: u8 = 0x01;
pub const oob_flag_commit: u8 = 0x04;
pub const oob_flag_has_ecc: u8 = 0x08;

pub const oob_min_bytes: usize = 16;
pub const oob_ext_bytes: usize = 20;
pub const unmapped_block: u32 = 0xFFFF_FFFF;

pub const OobMeta = struct {
    bad_marker: u8,
    flags: u8,
    logical_block: u32,
    generation: u32,
    erase_count: u32,
    data_crc32: u32,
    has_ext_crc: bool,

    pub fn isPopulated(self: OobMeta) bool {
        return (self.flags & oob_flag_populated) != 0;
    }

    pub fn isCommit(self: OobMeta) bool {
        return (self.flags & oob_flag_commit) != 0;
    }

    pub fn hasEcc(self: OobMeta) bool {
        return (self.flags & oob_flag_has_ecc) != 0;
    }
};

pub fn encodeSpare(
    spare_out: []u8,
    page_data: []const u8,
    oob_header_bytes: usize,
    ecc_opt: ?EccHook,
    lb: u32,
    gen: u32,
    erase_count: u32,
    page_idx: u32,
    populated: bool,
    is_commit: bool,
) Error!void {
    @memset(spare_out, 0xFF);
    const data_crc = types.crc32(page_data);
    var flags: u8 = oob_magic_val;
    if (populated) flags |= oob_flag_populated;
    if (is_commit) flags |= oob_flag_commit;
    if (ecc_opt != null) flags |= oob_flag_has_ecc;

    spare_out[0] = 0xFF; // Good block marker.
    spare_out[1] = flags;
    types.writeU32Le(spare_out[2..6], lb);
    types.writeU32Le(spare_out[6..10], gen);
    types.writeU32Le(spare_out[10..14], erase_count);

    var crc_input: [20]u8 = undefined;
    @memcpy(crc_input[0..14], spare_out[0..14]);
    types.writeU16Le(crc_input[14..16], @truncate(page_idx));
    types.writeU32Le(crc_input[16..20], data_crc);

    if (oob_header_bytes >= oob_ext_bytes) {
        types.writeU16Le(spare_out[14..16], types.crc16Ccitt(crc_input[0..16]));
        types.writeU32Le(spare_out[16..20], data_crc);
    } else {
        types.writeU16Le(spare_out[14..16], types.crc16Ccitt(crc_input[0..20]));
    }

    if (ecc_opt) |ecc| {
        try ecc.encode(page_data, spare_out[oob_header_bytes..]);
    }
}

pub fn decodeSpare(
    spare_in: []const u8,
    page_data: []const u8,
    oob_header_bytes: usize,
    page_idx: u32,
) ?OobMeta {
    if (spare_in[0] != 0xFF) return null;
    if ((spare_in[1] & oob_magic_mask) != oob_magic_val) return null;

    const data_crc = types.crc32(page_data);
    var crc_input: [20]u8 = undefined;
    @memcpy(crc_input[0..14], spare_in[0..14]);
    types.writeU16Le(crc_input[14..16], @truncate(page_idx));
    types.writeU32Le(crc_input[16..20], data_crc);

    const stored_crc16 = types.readU16Le(spare_in[14..16]);
    if (oob_header_bytes >= oob_ext_bytes) {
        if (types.crc16Ccitt(crc_input[0..16]) != stored_crc16) return null;
        const stored_data_crc = types.readU32Le(spare_in[16..20]);
        if (stored_data_crc != data_crc) return null;
        return .{
            .bad_marker = spare_in[0],
            .flags = spare_in[1],
            .logical_block = types.readU32Le(spare_in[2..6]),
            .generation = types.readU32Le(spare_in[6..10]),
            .erase_count = types.readU32Le(spare_in[10..14]),
            .data_crc32 = stored_data_crc,
            .has_ext_crc = true,
        };
    } else {
        if (types.crc16Ccitt(crc_input[0..20]) != stored_crc16) return null;
        return .{
            .bad_marker = spare_in[0],
            .flags = spare_in[1],
            .logical_block = types.readU32Le(spare_in[2..6]),
            .generation = types.readU32Le(spare_in[6..10]),
            .erase_count = types.readU32Le(spare_in[10..14]),
            .data_crc32 = data_crc,
            .has_ext_crc = false,
        };
    }
}

pub const AnchorGeometry = struct {
    page_size: u16,
    total_blocks: u32,
    pages_per_block: u32,
    logical_blocks: u32,
    anchor_gen: u32,
    bbt_len: u32,
};

pub fn encodeAnchorPage(
    page_out: []u8,
    bbt: *const BadBlockTable,
    page_size: u16,
    total_blocks: u32,
    pages_per_block: u32,
    logical_blocks: u32,
    anchor_gen: u32,
) Error!void {
    @memset(page_out, 0xFF);
    const bbt_len = try bbt.serialize(page_out[nand_anchor_header_bytes..]);
    const total_len = nand_anchor_header_bytes + bbt_len;

    types.writeU32Le(page_out[0..4], nand_anchor_magic);
    types.writeU16Le(page_out[4..6], nand_anchor_version);
    types.writeU16Le(page_out[6..8], page_size);
    types.writeU32Le(page_out[8..12], total_blocks);
    types.writeU32Le(page_out[12..16], pages_per_block);
    types.writeU32Le(page_out[16..20], logical_blocks);
    types.writeU32Le(page_out[20..24], anchor_gen);
    types.writeU32Le(page_out[24..28], @intCast(bbt_len));

    var hasher = types.Crc32Hasher{};
    hasher.update(page_out[0..28]);
    hasher.update(page_out[nand_anchor_header_bytes..total_len]);
    types.writeU32Le(page_out[28..32], hasher.final());
}

pub fn decodeAnchorPage(
    page_in: []const u8,
    expected_page_size: u16,
    expected_total_blocks: u32,
    expected_pages_per_block: u32,
) ?AnchorGeometry {
    if (page_in.len < nand_anchor_header_bytes) return null;
    if (types.readU32Le(page_in[0..4]) != nand_anchor_magic) return null;
    if (types.readU16Le(page_in[4..6]) != nand_anchor_version) return null;
    if (types.readU16Le(page_in[6..8]) != expected_page_size) return null;
    if (types.readU32Le(page_in[8..12]) != expected_total_blocks) return null;
    if (types.readU32Le(page_in[12..16]) != expected_pages_per_block) return null;

    const bbt_len = types.readU32Le(page_in[24..28]);
    if (nand_anchor_header_bytes + bbt_len > page_in.len) return null;

    var hasher = types.Crc32Hasher{};
    hasher.update(page_in[0..28]);
    hasher.update(page_in[nand_anchor_header_bytes .. nand_anchor_header_bytes + bbt_len]);
    if (hasher.final() != types.readU32Le(page_in[28..32])) return null;

    return .{
        .page_size = expected_page_size,
        .total_blocks = expected_total_blocks,
        .pages_per_block = expected_pages_per_block,
        .logical_blocks = types.readU32Le(page_in[16..20]),
        .anchor_gen = types.readU32Le(page_in[20..24]),
        .bbt_len = bbt_len,
    };
}
