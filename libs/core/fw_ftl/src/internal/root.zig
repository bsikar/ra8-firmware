//! Pure decision core of the Flash Translation Layer (`fw_ftl`).
//!
//! Everything here is arithmetic over caller-owned tables: no pointers into
//! the underlying device, no logging, no externs. The exported API in
//! `../fw_ftl_abi.zig` owns pointer nullability, the presented vtable and
//! the calls down into `ra8_io_blockdev_*`.

const std = @import("std");

/// `ra8_err_t` (see `fw_core.err`).
pub const Err = u16;

pub const ok: Err = 0;
pub const err_no_mem: Err = 0x102;
pub const err_invalid_arg: Err = 0x103;
pub const err_invalid_size: Err = 0x105;
pub const err_no_data: Err = 0x10A;
pub const err_not_initialized: Err = 0x10F;
pub const err_out_of_range: Err = 0x208;
pub const err_null_ptr: Err = 0x504;

/// `fw_ftl_const_t` and the implementation-private `fw_ftl_impl_const_t`.
pub const unmapped: u16 = 0xFFFF;
pub const max_pblocks: u32 = 0xFFFE;
pub const min_spare: u32 = 1;
pub const one_block: u32 = 1;
pub const req_erase_unit: u32 = 1;
pub const count_max: u32 = 0xFFFF_FFFF;

/// `k_ra8_io_block_size_bytes`.
pub const block_size_bytes: u32 = 512;

/// `fw_ftl_pstate_t`.
pub const pstate_free: u8 = 0;
pub const pstate_live: u8 = 1;
pub const pstate_stale: u8 = 2;

/// `fw_ftl_pblock_t` -- caller-owned metadata for one physical erase block.
pub const Pblock = extern struct {
    erase_count: u32 = 0,
    state: u8 = 0,
};

/// `ra8_io_blockdev_caps_t`.
pub const Caps = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

comptime {
    // The C ABI shapes, asserted on every target the archive is built for.
    std.debug.assert(@sizeOf(Pblock) == 8);
    std.debug.assert(@alignOf(Pblock) == 4);
    std.debug.assert(@offsetOf(Pblock, "erase_count") == 0);
    std.debug.assert(@offsetOf(Pblock, "state") == 4);

    std.debug.assert(@sizeOf(Caps) == 20);
    std.debug.assert(@offsetOf(Caps, "logical_block_bytes") == 12);
    std.debug.assert(@offsetOf(Caps, "erase_value") == 14);
    std.debug.assert(@offsetOf(Caps, "must_erase_before_write") == 15);
    std.debug.assert(@offsetOf(Caps, "read_only") == 16);
}

/// Result of a check that either yields a value or an `ra8_err_t`.
pub fn Outcome(comptime T: type) type {
    return union(enum) {
        value: T,
        fault: Err,
    };
}

/// `internal_bounds`: two single-condition checks, in the C's order.
///
/// The second comparison is written on the C's `logical_blocks - count`
/// form, which is safe precisely because the first check already rejected
/// `count > logical_blocks`.
pub fn boundsStatus(logical_blocks: u32, lba: u32, count: u32) Err {
    if (count > logical_blocks) {
        return err_out_of_range;
    }
    if (lba > logical_blocks - count) {
        return err_out_of_range;
    }
    return ok;
}

/// Sizing half of `internal_validate_init_args` (the NULL half is pointer
/// nullability and lives in the exported API).
pub fn initSizingStatus(logical_blocks: u32, physical_blocks: u32) Err {
    if (logical_blocks == 0) {
        return err_invalid_size;
    }
    if (physical_blocks > max_pblocks) {
        return err_invalid_size;
    }
    return ok;
}

/// `internal_check_caps`: four single-condition rejections, then the medium
/// erase value is snapshotted. Order matters: read-only is judged before the
/// erase unit, which is judged before capacity, which is judged before spare.
pub fn checkCaps(caps: Caps, logical_blocks: u32, physical_blocks: u32) Outcome(u8) {
    if (caps.read_only) {
        return .{ .fault = err_invalid_arg };
    }
    if (caps.erase_unit_blocks != req_erase_unit) {
        return .{ .fault = err_invalid_arg };
    }
    if (caps.block_count < physical_blocks) {
        return .{ .fault = err_invalid_arg };
    }
    if (logical_blocks >= physical_blocks or physical_blocks - logical_blocks < min_spare) {
        return .{ .fault = err_invalid_arg };
    }
    return .{ .value = caps.erase_value };
}

/// `internal_pick_free`: least-erased FREE block, first index winning a tie.
///
/// The C keeps a `found` flag and skips any candidate whose count is `>=` the
/// incumbent's, so the LOWEST index among equally-worn free blocks is chosen.
pub fn pickFree(pblocks: []const Pblock) ?u32 {
    var found = false;
    var best: u32 = 0;
    var bestc: u32 = 0;
    for (pblocks, 0..) |pb, i| {
        if (pb.state != pstate_free) {
            continue;
        }
        if (found and pb.erase_count >= bestc) {
            continue;
        }
        found = true;
        best = @intCast(i);
        bestc = pb.erase_count;
    }
    return if (found) best else null;
}

/// The FTL's own capabilities: a free-overwrite device of `logical_blocks`
/// blocks that never needs an explicit erase.
pub fn presentedCaps(logical_blocks: u32, erase_value: u8) Caps {
    return .{
        .block_count = logical_blocks,
        .erase_unit_blocks = one_block,
        .program_size_bytes = block_size_bytes,
        .logical_block_bytes = @intCast(block_size_bytes),
        .erase_value = erase_value,
        .must_erase_before_write = false,
        .read_only = false,
    };
}

/// `internal_reset_tables`: cold-start state for both caller tables.
pub fn resetTables(map: []u16, pblocks: []Pblock) void {
    for (map) |*entry| {
        entry.* = unmapped;
    }
    for (pblocks) |*pb| {
        pb.state = pstate_free;
        pb.erase_count = 0;
    }
}

/// Wear-levelling diagnostic. Note the C seeds `lo` with `count_max` and
/// never clamps it, so a zero-length physical table reports
/// `max = 0, min = 0xFFFFFFFF`. Preserved deliberately.
pub const Wear = struct { max: u32, min: u32 };

pub fn wearStats(pblocks: []const Pblock) Wear {
    var hi: u32 = 0;
    var lo: u32 = count_max;
    for (pblocks) |pb| {
        if (pb.erase_count > hi) {
            hi = pb.erase_count;
        }
        if (pb.erase_count < lo) {
            lo = pb.erase_count;
        }
    }
    return .{ .max = hi, .min = lo };
}

/// Commit half of `internal_write_one`, run only after the program succeeded:
/// the superseded physical block goes STALE, the new one LIVE, and the map
/// is re-pointed.
pub fn commitWrite(map: []u16, pblocks: []Pblock, lbn: u32, phys: u32) void {
    const old = map[lbn];
    if (old != unmapped) {
        pblocks[old].state = pstate_stale;
    }
    pblocks[phys].state = pstate_live;
    map[lbn] = @intCast(phys);
}

/// One logical block of `internal_dev_erase`: an unmapped block is left
/// alone, a mapped one is unmapped and its physical block marked STALE.
pub fn unmapOne(map: []u16, pblocks: []Pblock, lbn: u32) void {
    const old = map[lbn];
    if (old != unmapped) {
        pblocks[old].state = pstate_stale;
        map[lbn] = unmapped;
    }
}

/// Byte offset of block `i` inside a `count`-block transfer buffer.
pub fn blockOffset(i: u32) usize {
    return @as(usize, i) * @as(usize, block_size_bytes);
}

// Checkpoint: the canonical persistent metadata format
// (checkpoint arithmetic). Everything below is pure arithmetic over
// caller-owned storage: the wire codec, CRC-32/ISO-HDLC, the bounded scratch
// window validator, and the encode/commit passes. Pointer nullability, the
// aliasing addresses and the log lines stay in the exported API.

pub const err_invalid_state: Err = 0x104;
pub const err_not_supported: Err = 0x107;
pub const err_crc_mismatch: Err = 0x405;

/// `fw_ftl_checkpoint_const_t`.
pub const ck_magic: u32 = 0x4C54_4652;
pub const ck_legacy_magic_le: u32 = 0x4654_4C31;
pub const ck_legacy_magic_swapped: u32 = 0x314C_5446;
pub const ck_version: u16 = 1;
pub const ck_header_bytes: u32 = 20;
pub const ck_crc_bytes: u32 = 4;
pub const ck_fixed_bytes: u32 = 24;
pub const ck_map_entry_bytes: u32 = 2;
pub const ck_pblock_entry_bytes: u32 = 5;
pub const ck_pblock_state_offset: u32 = 4;
pub const ck_off_version: u32 = 4;
pub const ck_off_header_bytes: u32 = 6;
pub const ck_off_total_bytes: u32 = 8;
pub const ck_off_logical_blocks: u32 = 12;
pub const ck_off_physical_blocks: u32 = 16;
pub const ck_scratch_bytes: u32 = 512;
pub const ck_bits_per_byte: u32 = 8;
pub const ck_bitmap_blocks: u32 = 4096;
pub const ck_crc_seed: u32 = 0xFFFF_FFFF;
pub const ck_crc_poly: u32 = 0xEDB8_8320;

/// `internal_get_le16`.
pub fn getLe16(in: []const u8) u16 {
    return @as(u16, in[0]) | (@as(u16, in[1]) << 8);
}

/// `internal_get_le32`.
pub fn getLe32(in: []const u8) u32 {
    return @as(u32, in[0]) | (@as(u32, in[1]) << 8) | (@as(u32, in[2]) << 16) |
        (@as(u32, in[3]) << 24);
}

/// `internal_put_le16`.
pub fn putLe16(out: []u8, value: u16) void {
    out[0] = @truncate(value);
    out[1] = @truncate(value >> 8);
}

/// `internal_put_le32`.
pub fn putLe32(out: []u8, value: u32) void {
    out[0] = @truncate(value);
    out[1] = @truncate(value >> 8);
    out[2] = @truncate(value >> 16);
    out[3] = @truncate(value >> 24);
}

/// `internal_crc32`: CRC-32/ISO-HDLC, bit-by-bit, no lookup table.
///
/// The C builds its mask as `0U - (crc & 1U)`, which relies on unsigned wrap;
/// `-%` keeps that exact shape instead of trapping.
pub fn crc32(data: []const u8) u32 {
    var crc: u32 = ck_crc_seed;
    for (data) |byte| {
        crc ^= byte;
        var bit: u32 = 0;
        while (bit < ck_bits_per_byte) : (bit += 1) {
            const mask: u32 = 0 -% (crc & 1);
            crc = (crc >> 1) ^ (ck_crc_poly & mask);
        }
    }
    return crc ^ ck_crc_seed;
}

/// `internal_ranges_overlap`, taking the two bases as integer addresses.
///
/// Fails closed: an empty span never overlaps, and a non-empty span whose
/// inclusive end would not be representable is reported as overlapping.
pub fn rangesOverlap(first: usize, first_bytes: u32, second: usize, second_bytes: u32) bool {
    if (first_bytes == 0) {
        return false;
    }
    if (second_bytes == 0) {
        return false;
    }
    const top = std.math.maxInt(usize);
    if (first > top - (@as(usize, first_bytes) - 1)) {
        return true;
    }
    if (second > top - (@as(usize, second_bytes) - 1)) {
        return true;
    }
    const first_end = first + @as(usize, first_bytes) - 1;
    const second_end = second + @as(usize, second_bytes) - 1;
    if (first > second_end) {
        return false;
    }
    return second <= first_end;
}

/// `internal_size_values`: the exact wire length, with both multiplications
/// and both sums proven to fit in `uint32_t` first.
pub fn sizeValues(logical_blocks: u32, physical_blocks: u32) Outcome(u32) {
    if (logical_blocks == 0) {
        return .{ .fault = err_invalid_size };
    }
    if (physical_blocks > max_pblocks) {
        return .{ .fault = err_invalid_size };
    }
    if (physical_blocks <= logical_blocks) {
        return .{ .fault = err_invalid_size };
    }
    const top = std.math.maxInt(u32);
    var total: u32 = ck_fixed_bytes;
    if (logical_blocks > (top - total) / ck_map_entry_bytes) {
        return .{ .fault = err_invalid_size };
    }
    total += logical_blocks * ck_map_entry_bytes;
    if (physical_blocks > (top - total) / ck_pblock_entry_bytes) {
        return .{ .fault = err_invalid_size };
    }
    return .{ .value = total + physical_blocks * ck_pblock_entry_bytes };
}

/// `internal_bit_was_set`: sample then set, reporting prior ownership.
pub fn bitWasSet(bitmap: []u8, bit: u32) bool {
    const byte = bit / ck_bits_per_byte;
    const mask = @as(u8, 1) << @intCast(bit % ck_bits_per_byte);
    const was = (bitmap[byte] & mask) != 0;
    bitmap[byte] |= mask;
    return was;
}

/// `internal_bit_is_set`.
pub fn bitIsSet(bitmap: []const u8, bit: u32) bool {
    const byte = bit / ck_bits_per_byte;
    const mask = @as(u8, 1) << @intCast(bit % ck_bits_per_byte);
    return (bitmap[byte] & mask) != 0;
}

/// `internal_window_mark`: an index past the geometry is fatal, an index
/// outside the current window belongs to a later pass, and an in-window index
/// is a duplicate only if some earlier map entry already claimed it.
pub fn windowMark(physical_blocks: u32, scratch: []u8, base: u32, count: u32, phys: u16) Err {
    if (@as(u32, phys) >= physical_blocks) {
        return err_invalid_state;
    }
    if (@as(u32, phys) < base) {
        return ok;
    }
    if (@as(u32, phys) - base >= count) {
        return ok;
    }
    if (bitWasSet(scratch, @as(u32, phys) - base)) {
        return err_invalid_state;
    }
    return ok;
}

/// `internal_native_window`: one bounded window of the LIVE tables.
pub fn nativeWindow(
    map: []const u16,
    pblocks: []const Pblock,
    scratch: []u8,
    base: u32,
    count: u32,
) Err {
    @memset(scratch[0..ck_scratch_bytes], 0);
    const physical: u32 = @intCast(pblocks.len);
    for (map) |phys| {
        if (phys == unmapped) {
            continue;
        }
        const marked = windowMark(physical, scratch, base, count, phys);
        if (marked != ok) {
            return marked;
        }
    }
    var rel: u32 = 0;
    while (rel < count) : (rel += 1) {
        const state = pblocks[base + rel].state;
        if (state > pstate_stale) {
            return err_invalid_state;
        }
        if (bitIsSet(scratch, rel) != (state == pstate_live)) {
            return err_invalid_state;
        }
    }
    return ok;
}

/// `internal_validate_native`: every 4096-block window of the live tables.
pub fn validateNative(map: []const u16, pblocks: []const Pblock, scratch: []u8) Err {
    const physical: u32 = @intCast(pblocks.len);
    var base: u32 = 0;
    while (base < physical) : (base += ck_bitmap_blocks) {
        const left = physical - base;
        const count = if (left < ck_bitmap_blocks) left else ck_bitmap_blocks;
        const valid = nativeWindow(map, pblocks, scratch, base, count);
        if (valid != ok) {
            return valid;
        }
    }
    return ok;
}

/// `internal_wire_window`: the same window pass, read straight off the wire.
pub fn wireWindow(
    buf: []const u8,
    logical_blocks: u32,
    physical_blocks: u32,
    map_offset: u32,
    pb_offset: u32,
    scratch: []u8,
    base: u32,
    count: u32,
) Err {
    @memset(scratch[0..ck_scratch_bytes], 0);
    var lbn: u32 = 0;
    while (lbn < logical_blocks) : (lbn += 1) {
        const entry = map_offset + (lbn * ck_map_entry_bytes);
        const phys = getLe16(buf[entry..]);
        if (phys == unmapped) {
            continue;
        }
        const marked = windowMark(physical_blocks, scratch, base, count, phys);
        if (marked != ok) {
            return marked;
        }
    }
    var rel: u32 = 0;
    while (rel < count) : (rel += 1) {
        const entry = pb_offset + ((base + rel) * ck_pblock_entry_bytes);
        const state = buf[entry + ck_pblock_state_offset];
        if (state > pstate_stale) {
            return err_invalid_state;
        }
        if (bitIsSet(scratch, rel) != (state == pstate_live)) {
            return err_invalid_state;
        }
    }
    return ok;
}

/// `internal_validate_wire`: the whole payload, without touching live state.
pub fn validateWire(
    buf: []const u8,
    logical_blocks: u32,
    physical_blocks: u32,
    scratch: []u8,
) Err {
    const map_offset = ck_header_bytes;
    const pb_offset = map_offset + (logical_blocks * ck_map_entry_bytes);
    var base: u32 = 0;
    while (base < physical_blocks) : (base += ck_bitmap_blocks) {
        const left = physical_blocks - base;
        const count = if (left < ck_bitmap_blocks) left else ck_bitmap_blocks;
        const valid = wireWindow(
            buf,
            logical_blocks,
            physical_blocks,
            map_offset,
            pb_offset,
            scratch,
            base,
            count,
        );
        if (valid != ok) {
            return valid;
        }
    }
    return ok;
}

/// `internal_validate_header`: magic (both legacy byte orders refused as
/// not_supported), version, header size, exact length, geometry, then CRC.
pub fn validateHeader(
    buf: []const u8,
    buf_len: u32,
    need: u32,
    logical_blocks: u32,
    physical_blocks: u32,
) Err {
    if (buf_len < ck_crc_bytes) {
        return err_invalid_size;
    }
    const magic = getLe32(buf);
    if (magic == ck_legacy_magic_le) {
        return err_not_supported;
    }
    if (magic == ck_legacy_magic_swapped) {
        return err_not_supported;
    }
    if (magic != ck_magic) {
        return err_invalid_state;
    }
    if (buf_len < ck_fixed_bytes) {
        return err_invalid_size;
    }
    if (getLe16(buf[ck_off_version..]) != ck_version) {
        return err_not_supported;
    }
    if (getLe16(buf[ck_off_header_bytes..]) != @as(u16, @intCast(ck_header_bytes))) {
        return err_invalid_size;
    }
    if (getLe32(buf[ck_off_total_bytes..]) != buf_len) {
        return err_invalid_size;
    }
    if (buf_len != need) {
        return err_invalid_size;
    }
    if (getLe32(buf[ck_off_logical_blocks..]) != logical_blocks) {
        return err_invalid_arg;
    }
    if (getLe32(buf[ck_off_physical_blocks..]) != physical_blocks) {
        return err_invalid_arg;
    }
    const crc_offset = buf_len - ck_crc_bytes;
    return if (crc32(buf[0..crc_offset]) == getLe32(buf[crc_offset..]))
        ok
    else
        err_crc_mismatch;
}

/// `internal_encode`: the validated live state, field by field, little-endian.
pub fn encode(map: []const u16, pblocks: []const Pblock, buf: []u8, need: u32) void {
    putLe32(buf, ck_magic);
    putLe16(buf[ck_off_version..], ck_version);
    putLe16(buf[ck_off_header_bytes..], @intCast(ck_header_bytes));
    putLe32(buf[ck_off_total_bytes..], need);
    putLe32(buf[ck_off_logical_blocks..], @intCast(map.len));
    putLe32(buf[ck_off_physical_blocks..], @intCast(pblocks.len));
    var offset: u32 = ck_header_bytes;
    for (map) |entry| {
        putLe16(buf[offset..], entry);
        offset += ck_map_entry_bytes;
    }
    for (pblocks) |pb| {
        putLe32(buf[offset..], pb.erase_count);
        buf[offset + ck_pblock_state_offset] = pb.state;
        offset += ck_pblock_entry_bytes;
    }
    const sum = crc32(buf[0..offset]);
    putLe32(buf[offset..], sum);
}

/// `internal_decode_commit`: run only once every validation pass has passed.
pub fn decodeCommit(map: []u16, pblocks: []Pblock, buf: []const u8) void {
    var offset: u32 = ck_header_bytes;
    for (map) |*entry| {
        entry.* = getLe16(buf[offset..]);
        offset += ck_map_entry_bytes;
    }
    for (pblocks) |*pb| {
        pb.erase_count = getLe32(buf[offset..]);
        pb.state = buf[offset + ck_pblock_state_offset];
        offset += ck_pblock_entry_bytes;
    }
}

test "fw_ftl core bounds, wear, endian, overlap, and bitmap helpers" {
    const testing = std.testing;
    try testing.expectEqual(ok, boundsStatus(8, 0, 8));
    try testing.expectEqual(err_out_of_range, boundsStatus(8, 7, 2));
    try testing.expectEqual(ok, boundsStatus(8, 0, 0));
    try testing.expectEqual(err_out_of_range, boundsStatus(8, 8, 1));
    try testing.expectEqual(ok, initSizingStatus(4, 6));
    try testing.expectEqual(err_invalid_size, initSizingStatus(0, 4));
    try testing.expectEqual(err_invalid_size, initSizingStatus(4, max_pblocks + 1));

    var map = [_]u16{ 0, 0, 0, 0 };
    var pblocks: [6]Pblock = @splat(.{});
    resetTables(&map, &pblocks);
    try testing.expectEqual(unmapped, map[0]);
    try testing.expectEqual(@as(?u32, 0), pickFree(&pblocks));
    commitWrite(&map, &pblocks, 0, 0);
    try testing.expectEqual(@as(u16, 0), map[0]);
    try testing.expectEqual(pstate_live, pblocks[0].state);
    unmapOne(&map, &pblocks, 0);
    try testing.expectEqual(unmapped, map[0]);
    try testing.expectEqual(pstate_stale, pblocks[0].state);

    var le_buf: [4]u8 = @splat(0);
    putLe16(le_buf[0..2], 0x1234);
    try testing.expectEqual(@as(u16, 0x1234), getLe16(le_buf[0..2]));
    putLe32(&le_buf, 0x89AB_CDEF);
    try testing.expectEqual(@as(u32, 0x89AB_CDEF), getLe32(&le_buf));
    try testing.expect(rangesOverlap(100, 16, 112, 8));
    try testing.expect(!rangesOverlap(100, 16, 116, 8));
    try testing.expectEqual(@as(u32, 0xCBF43926), crc32("123456789"));
}

const core = @This();

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

fn freshPblocks(comptime n: usize) [n]core.Pblock {
    return @as([n]core.Pblock, @splat(.{}));
}

test "layout: Pblock matches the C ABI" {
    try expectEqual(@as(usize, 8), @sizeOf(core.Pblock));
    try expectEqual(@as(usize, 0), @offsetOf(core.Pblock, "erase_count"));
    try expectEqual(@as(usize, 4), @offsetOf(core.Pblock, "state"));
}

test "layout: Caps matches the C ABI" {
    try expectEqual(@as(usize, 20), @sizeOf(core.Caps));
    try expectEqual(@as(usize, 12), @offsetOf(core.Caps, "logical_block_bytes"));
    try expectEqual(@as(usize, 16), @offsetOf(core.Caps, "read_only"));
}

test "constants keep their C values" {
    try expectEqual(@as(u16, 0xFFFF), core.unmapped);
    try expectEqual(@as(u32, 0xFFFE), core.max_pblocks);
    try expectEqual(@as(u32, 1), core.min_spare);
    try expectEqual(@as(u32, 512), core.block_size_bytes);
    try expectEqual(@as(u8, 0), core.pstate_free);
    try expectEqual(@as(u8, 1), core.pstate_live);
    try expectEqual(@as(u8, 2), core.pstate_stale);
}

test "bounds: a range inside the presented capacity is accepted" {
    try expectEqual(core.ok, core.boundsStatus(16, 0, 16));
    try expectEqual(core.ok, core.boundsStatus(16, 15, 1));
    try expectEqual(core.ok, core.boundsStatus(16, 4, 0));
}

test "bounds: count past the capacity is rejected before the lba check" {
    try expectEqual(core.err_out_of_range, core.boundsStatus(16, 0, 17));
    try expectEqual(core.err_out_of_range, core.boundsStatus(0, 0, 1));
}

test "bounds: a range running off the end is rejected" {
    try expectEqual(core.err_out_of_range, core.boundsStatus(16, 15, 2));
    try expectEqual(core.err_out_of_range, core.boundsStatus(16, 16, 1));
    try expectEqual(core.err_out_of_range, core.boundsStatus(16, 17, 0));
}

test "init sizing: zero logical blocks is invalid_size" {
    try expectEqual(core.err_invalid_size, core.initSizingStatus(0, 8));
}

test "init sizing: physical blocks past the ceiling is invalid_size" {
    try expectEqual(core.err_invalid_size, core.initSizingStatus(1, core.max_pblocks + 1));
    try expectEqual(core.ok, core.initSizingStatus(1, core.max_pblocks));
}

test "check caps: a suitable device yields the erase value" {
    const caps: core.Caps = .{
        .block_count = 24,
        .erase_unit_blocks = 1,
        .program_size_bytes = 512,
        .logical_block_bytes = 512,
        .erase_value = 0xFF,
        .must_erase_before_write = true,
        .read_only = false,
    };
    switch (core.checkCaps(caps, 16, 24)) {
        .value => |v| try expectEqual(@as(u8, 0xFF), v),
        .fault => try expect(false),
    }
}

test "check caps: read-only is judged first" {
    var caps: core.Caps = .{ .block_count = 0, .erase_unit_blocks = 4, .read_only = true };
    switch (core.checkCaps(caps, 16, 24)) {
        .fault => |f| try expectEqual(core.err_invalid_arg, f),
        .value => try expect(false),
    }
    caps.read_only = false;
    switch (core.checkCaps(caps, 16, 24)) {
        .fault => |f| try expectEqual(core.err_invalid_arg, f),
        .value => try expect(false),
    }
}

test "check caps: capacity and the spare-block rule" {
    const small: core.Caps = .{ .block_count = 23, .erase_unit_blocks = 1, .erase_value = 0xFF };
    switch (core.checkCaps(small, 16, 24)) {
        .fault => |f| try expectEqual(core.err_invalid_arg, f),
        .value => try expect(false),
    }
    const no_spare: core.Caps = .{ .block_count = 16, .erase_unit_blocks = 1, .erase_value = 0xFF };
    switch (core.checkCaps(no_spare, 16, 16)) {
        .fault => |f| try expectEqual(core.err_invalid_arg, f),
        .value => try expect(false),
    }
    const one_spare: core.Caps = .{ .block_count = 17, .erase_unit_blocks = 1, .erase_value = 0x00 };
    switch (core.checkCaps(one_spare, 16, 17)) {
        .value => |v| try expectEqual(@as(u8, 0x00), v),
        .fault => try expect(false),
    }
}

test "pick free: no free block reports none" {
    var pblocks = freshPblocks(3);
    for (&pblocks) |*pb| pb.state = core.pstate_live;
    try expect(core.pickFree(&pblocks) == null);
    try expect(core.pickFree(pblocks[0..0]) == null);
}

test "pick free: the least-erased free block wins" {
    var pblocks = freshPblocks(4);
    pblocks[0] = .{ .erase_count = 9, .state = core.pstate_free };
    pblocks[1] = .{ .erase_count = 2, .state = core.pstate_live };
    pblocks[2] = .{ .erase_count = 3, .state = core.pstate_free };
    pblocks[3] = .{ .erase_count = 7, .state = core.pstate_stale };
    try expectEqual(@as(u32, 2), core.pickFree(&pblocks).?);
}

test "pick free: a tie goes to the lowest index" {
    var pblocks = freshPblocks(3);
    pblocks[0] = .{ .erase_count = 5, .state = core.pstate_free };
    pblocks[1] = .{ .erase_count = 5, .state = core.pstate_free };
    pblocks[2] = .{ .erase_count = 5, .state = core.pstate_free };
    try expectEqual(@as(u32, 0), core.pickFree(&pblocks).?);
}

test "presented caps: a free-overwrite device of the logical size" {
    const caps = core.presentedCaps(16, 0xFF);
    try expectEqual(@as(u32, 16), caps.block_count);
    try expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try expectEqual(@as(u32, 512), caps.program_size_bytes);
    try expectEqual(@as(u16, 512), caps.logical_block_bytes);
    try expectEqual(@as(u8, 0xFF), caps.erase_value);
    try expect(!caps.must_erase_before_write);
    try expect(!caps.read_only);
}

test "reset tables: cold-start state" {
    var map = [_]u16{ 3, 4, 5 };
    var pblocks = freshPblocks(3);
    pblocks[1] = .{ .erase_count = 12, .state = core.pstate_live };
    core.resetTables(&map, &pblocks);
    for (map) |entry| try expectEqual(core.unmapped, entry);
    for (pblocks) |pb| {
        try expectEqual(core.pstate_free, pb.state);
        try expectEqual(@as(u32, 0), pb.erase_count);
    }
}

test "wear stats: max and min across the table" {
    var pblocks = freshPblocks(4);
    pblocks[0].erase_count = 4;
    pblocks[1].erase_count = 9;
    pblocks[2].erase_count = 1;
    pblocks[3].erase_count = 6;
    const wear = core.wearStats(&pblocks);
    try expectEqual(@as(u32, 9), wear.max);
    try expectEqual(@as(u32, 1), wear.min);
}

test "wear stats: an empty table keeps the C's unclamped seed" {
    const pblocks: [0]core.Pblock = .{};
    const wear = core.wearStats(&pblocks);
    try expectEqual(@as(u32, 0), wear.max);
    try expectEqual(core.count_max, wear.min);
}

test "commit write: the superseded block goes stale" {
    var map = [_]u16{ 1, core.unmapped };
    var pblocks = freshPblocks(3);
    pblocks[1].state = core.pstate_live;
    core.commitWrite(&map, &pblocks, 0, 2);
    try expectEqual(@as(u16, 2), map[0]);
    try expectEqual(core.pstate_stale, pblocks[1].state);
    try expectEqual(core.pstate_live, pblocks[2].state);
}

test "commit write: a previously unmapped block stales nothing" {
    var map = [_]u16{core.unmapped};
    var pblocks = freshPblocks(2);
    core.commitWrite(&map, &pblocks, 0, 1);
    try expectEqual(@as(u16, 1), map[0]);
    try expectEqual(core.pstate_free, pblocks[0].state);
    try expectEqual(core.pstate_live, pblocks[1].state);
}

test "unmap one: mapped becomes stale, unmapped is untouched" {
    var map = [_]u16{ 2, core.unmapped };
    var pblocks = freshPblocks(3);
    pblocks[2].state = core.pstate_live;
    core.unmapOne(&map, &pblocks, 0);
    try expectEqual(core.unmapped, map[0]);
    try expectEqual(core.pstate_stale, pblocks[2].state);
    core.unmapOne(&map, &pblocks, 1);
    try expectEqual(core.unmapped, map[1]);
}

test "block offset: 512-byte stride" {
    try expectEqual(@as(usize, 0), core.blockOffset(0));
    try expectEqual(@as(usize, 512), core.blockOffset(1));
    try expectEqual(@as(usize, 512 * 7), core.blockOffset(7));
}

// Checkpoint core.

fn sized(logical: u32, physical: u32) !u32 {
    return switch (core.sizeValues(logical, physical)) {
        .value => |v| v,
        .fault => error.Unexpected,
    };
}

test "checkpoint constants keep their C values" {
    try expectEqual(@as(u32, 0x4C544652), core.ck_magic);
    try expectEqual(@as(u32, 0x46544C31), core.ck_legacy_magic_le);
    try expectEqual(@as(u32, 0x314C5446), core.ck_legacy_magic_swapped);
    try expectEqual(@as(u16, 1), core.ck_version);
    try expectEqual(@as(u32, 20), core.ck_header_bytes);
    try expectEqual(@as(u32, 24), core.ck_fixed_bytes);
    try expectEqual(@as(u32, 5), core.ck_pblock_entry_bytes);
    try expectEqual(@as(u32, 512), core.ck_scratch_bytes);
    try expectEqual(@as(u32, 4096), core.ck_bitmap_blocks);
    try expectEqual(@as(u16, 0x104), core.err_invalid_state);
    try expectEqual(@as(u16, 0x107), core.err_not_supported);
    try expectEqual(@as(u16, 0x405), core.err_crc_mismatch);
}

test "wire codec: little-endian round trips independent of host order" {
    var buf: [8]u8 = @splat(0);
    core.putLe16(buf[0..], 0xBEEF);
    core.putLe32(buf[2..], 0xDEADC0DE);
    try expectEqual(@as(u8, 0xEF), buf[0]);
    try expectEqual(@as(u8, 0xBE), buf[1]);
    try expectEqual(@as(u8, 0xDE), buf[2]);
    try expectEqual(@as(u8, 0xC0), buf[3]);
    try expectEqual(@as(u8, 0xAD), buf[4]);
    try expectEqual(@as(u8, 0xDE), buf[5]);
    try expectEqual(@as(u16, 0xBEEF), core.getLe16(buf[0..]));
    try expectEqual(@as(u32, 0xDEADC0DE), core.getLe32(buf[2..]));
}

test "wire codec: the saturated ends decode as the C documents" {
    const zeros: [4]u8 = @splat(0);
    const ones: [4]u8 = @splat(0xFF);
    try expectEqual(@as(u16, 0), core.getLe16(zeros[0..]));
    try expectEqual(@as(u32, 0), core.getLe32(zeros[0..]));
    try expectEqual(@as(u16, 0xFFFF), core.getLe16(ones[0..]));
    try expectEqual(@as(u32, 0xFFFFFFFF), core.getLe32(ones[0..]));
}

test "crc32: the ISO-HDLC check vector and the empty span" {
    try expectEqual(@as(u32, 0xCBF43926), core.crc32("123456789"));
    try expectEqual(@as(u32, 0), core.crc32(""));
}

test "crc32: one flipped bit changes the checksum" {
    var payload = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const before = core.crc32(payload[0..]);
    payload[3] ^= 0x01;
    try expect(before != core.crc32(payload[0..]));
}

test "ranges overlap: an empty span never overlaps" {
    try expect(!core.rangesOverlap(0x1000, 0, 0x1000, 16));
    try expect(!core.rangesOverlap(0x1000, 16, 0x1000, 0));
}

test "ranges overlap: touching, nested and disjoint spans" {
    try expect(core.rangesOverlap(0x1000, 16, 0x100F, 1));
    try expect(!core.rangesOverlap(0x1000, 16, 0x1010, 1));
    try expect(core.rangesOverlap(0x1000, 16, 0x1004, 4));
    try expect(!core.rangesOverlap(0x1010, 16, 0x1000, 16));
}

test "ranges overlap: an unrepresentable end fails closed" {
    const top = std.math.maxInt(usize);
    try expect(core.rangesOverlap(top, 2, 0x10, 1));
    try expect(core.rangesOverlap(0x10, 1, top, 2));
}

test "size values: the geometry rejections, in the C's order" {
    try expectEqual(core.err_invalid_size, core.sizeValues(0, 8).fault);
    try expectEqual(core.err_invalid_size, core.sizeValues(4, core.max_pblocks + 1).fault);
    try expectEqual(core.err_invalid_size, core.sizeValues(8, 8).fault);
    try expectEqual(core.err_invalid_size, core.sizeValues(9, 8).fault);
}

test "size values: header, map and physical records add up exactly" {
    try expectEqual(@as(u32, 24 + 4 * 2 + 6 * 5), try sized(4, 6));
    try expectEqual(@as(u32, 24 + 1 * 2 + 2 * 5), try sized(1, 2));
}

test "bitmap: a bit reports its prior state and then stays set" {
    var bitmap: [8]u8 = @splat(0);
    try expect(!core.bitIsSet(bitmap[0..], 9));
    try expect(!core.bitWasSet(bitmap[0..], 9));
    try expect(core.bitIsSet(bitmap[0..], 9));
    try expect(core.bitWasSet(bitmap[0..], 9));
    try expectEqual(@as(u8, 0x02), bitmap[1]);
    try expectEqual(@as(u8, 0), bitmap[0]);
}

test "window mark: out of range is fatal, out of window is a later pass" {
    var scratch: [512]u8 = @splat(0);
    try expectEqual(core.err_invalid_state, core.windowMark(6, scratch[0..], 0, 6, 6));
    try expectEqual(core.ok, core.windowMark(8192, scratch[0..], 4096, 4096, 3));
    try expectEqual(core.ok, core.windowMark(8192, scratch[0..], 0, 4096, 5000));
    try expectEqual(@as(u8, 0), scratch[0]);
}

test "window mark: a second claim on one physical block is a duplicate" {
    var scratch: [512]u8 = @splat(0);
    try expectEqual(core.ok, core.windowMark(6, scratch[0..], 0, 6, 2));
    try expectEqual(core.err_invalid_state, core.windowMark(6, scratch[0..], 0, 6, 2));
}

test "validate native: a consistent cold-start table passes" {
    var map: [4]u16 = @splat(core.unmapped);
    var pblocks = freshPblocks(6);
    var scratch: [512]u8 = @splat(0);
    try expectEqual(core.ok, core.validateNative(map[0..], pblocks[0..], scratch[0..]));
}

test "validate native: a mapped block must be LIVE and a LIVE block mapped" {
    var map: [4]u16 = @splat(core.unmapped);
    var pblocks = freshPblocks(6);
    var scratch: [512]u8 = @splat(0);

    map[1] = 3;
    try expectEqual(core.err_invalid_state, core.validateNative(map[0..], pblocks[0..], scratch[0..]));
    pblocks[3].state = core.pstate_live;
    try expectEqual(core.ok, core.validateNative(map[0..], pblocks[0..], scratch[0..]));

    pblocks[4].state = core.pstate_live;
    try expectEqual(core.err_invalid_state, core.validateNative(map[0..], pblocks[0..], scratch[0..]));
    pblocks[4].state = core.pstate_stale;
    try expectEqual(core.ok, core.validateNative(map[0..], pblocks[0..], scratch[0..]));
}

test "validate native: an unknown physical state is rejected" {
    var map: [4]u16 = @splat(core.unmapped);
    var pblocks = freshPblocks(6);
    var scratch: [512]u8 = @splat(0);
    pblocks[2].state = core.pstate_stale + 1;
    try expectEqual(core.err_invalid_state, core.validateNative(map[0..], pblocks[0..], scratch[0..]));
}

test "validate native: two logical blocks may not share a physical block" {
    var map: [4]u16 = @splat(core.unmapped);
    var pblocks = freshPblocks(6);
    var scratch: [512]u8 = @splat(0);
    map[0] = 1;
    map[2] = 1;
    pblocks[1].state = core.pstate_live;
    try expectEqual(core.err_invalid_state, core.validateNative(map[0..], pblocks[0..], scratch[0..]));
}

test "encode/decode: a checkpoint round trips through the wire format" {
    var map = [_]u16{ 2, core.unmapped, 5, core.unmapped };
    var pblocks = freshPblocks(6);
    pblocks[2] = .{ .erase_count = 7, .state = core.pstate_live };
    pblocks[5] = .{ .erase_count = 0x01020304, .state = core.pstate_live };
    pblocks[4] = .{ .erase_count = 1, .state = core.pstate_stale };

    const need = try sized(4, 6);
    var wire: [64]u8 = @splat(0);
    core.encode(map[0..], pblocks[0..], wire[0..need], need);

    try expectEqual(core.ck_magic, core.getLe32(wire[0..]));
    try expectEqual(core.ck_version, core.getLe16(wire[core.ck_off_version..]));
    try expectEqual(@as(u16, 20), core.getLe16(wire[core.ck_off_header_bytes..]));
    try expectEqual(need, core.getLe32(wire[core.ck_off_total_bytes..]));
    try expectEqual(@as(u32, 4), core.getLe32(wire[core.ck_off_logical_blocks..]));
    try expectEqual(@as(u32, 6), core.getLe32(wire[core.ck_off_physical_blocks..]));

    var back_map: [4]u16 = @splat(0);
    var back_pblocks = freshPblocks(6);
    core.decodeCommit(back_map[0..], back_pblocks[0..], wire[0..need]);
    try expectEqual(map, back_map);
    for (pblocks, back_pblocks) |want, got| {
        try expectEqual(want.erase_count, got.erase_count);
        try expectEqual(want.state, got.state);
    }
}

test "validate header: the happy path accepts an encoded checkpoint" {
    var map: [4]u16 = @splat(core.unmapped);
    var pblocks = freshPblocks(6);
    const need = try sized(4, 6);
    var wire: [64]u8 = @splat(0);
    core.encode(map[0..], pblocks[0..], wire[0..need], need);
    try expectEqual(core.ok, core.validateHeader(wire[0..need], need, need, 4, 6));
}

test "validate header: both legacy byte orders are not_supported" {
    var wire: [64]u8 = @splat(0);
    core.putLe32(wire[0..], core.ck_legacy_magic_le);
    try expectEqual(core.err_not_supported, core.validateHeader(wire[0..24], 24, 24, 4, 6));
    core.putLe32(wire[0..], core.ck_legacy_magic_swapped);
    try expectEqual(core.err_not_supported, core.validateHeader(wire[0..24], 24, 24, 4, 6));
}

test "validate header: the rejection order from magic to CRC" {
    var map: [4]u16 = @splat(core.unmapped);
    var pblocks = freshPblocks(6);
    const need = try sized(4, 6);
    var wire: [64]u8 = @splat(0);
    core.encode(map[0..], pblocks[0..], wire[0..need], need);

    // Too short to even hold a trailer.
    try expectEqual(core.err_invalid_size, core.validateHeader(wire[0..2], 2, need, 4, 6));
    // Foreign magic.
    var alien = wire;
    core.putLe32(alien[0..], 0x11223344);
    try expectEqual(core.err_invalid_state, core.validateHeader(alien[0..need], need, need, 4, 6));
    // Right magic, but shorter than the fixed header plus trailer.
    var stub: [8]u8 = @splat(0);
    core.putLe32(stub[0..], core.ck_magic);
    try expectEqual(core.err_invalid_size, core.validateHeader(stub[0..8], 8, need, 4, 6));
    // Unknown version.
    var versioned = wire;
    core.putLe16(versioned[core.ck_off_version..], 2);
    try expectEqual(core.err_not_supported, core.validateHeader(versioned[0..need], need, need, 4, 6));
    // Header size that is not the version-1 header.
    var header = wire;
    core.putLe16(header[core.ck_off_header_bytes..], 21);
    try expectEqual(core.err_invalid_size, core.validateHeader(header[0..need], need, need, 4, 6));
    // Stored length disagreeing with the accessible length.
    var total = wire;
    core.putLe32(total[core.ck_off_total_bytes..], need + 1);
    try expectEqual(core.err_invalid_size, core.validateHeader(total[0..need], need, need, 4, 6));
    // Geometry that is not this FTL's.
    var geometry = wire;
    core.putLe32(geometry[core.ck_off_logical_blocks..], 3);
    try expectEqual(core.err_invalid_arg, core.validateHeader(geometry[0..need], need, need, 4, 6));
    geometry = wire;
    core.putLe32(geometry[core.ck_off_physical_blocks..], 7);
    try expectEqual(core.err_invalid_arg, core.validateHeader(geometry[0..need], need, need, 4, 6));
    // A payload byte edited without refreshing the trailer.
    var corrupt = wire;
    corrupt[core.ck_header_bytes] ^= 0xFF;
    try expectEqual(core.err_crc_mismatch, core.validateHeader(corrupt[0..need], need, need, 4, 6));
}

test "validate header: a length that is not this geometry's is invalid_size" {
    var map: [4]u16 = @splat(core.unmapped);
    var pblocks = freshPblocks(6);
    const need = try sized(4, 6);
    var wire: [64]u8 = @splat(0);
    core.encode(map[0..], pblocks[0..], wire[0..need], need);
    try expectEqual(core.err_invalid_size, core.validateHeader(wire[0..need], need, need + 5, 4, 6));
}

test "validate wire: the payload invariants are checked without live state" {
    var map = [_]u16{ 2, core.unmapped, core.unmapped, core.unmapped };
    var pblocks = freshPblocks(6);
    pblocks[2].state = core.pstate_live;
    const need = try sized(4, 6);
    var wire: [64]u8 = @splat(0);
    var scratch: [512]u8 = @splat(0);
    core.encode(map[0..], pblocks[0..], wire[0..need], need);
    try expectEqual(core.ok, core.validateWire(wire[0..need], 4, 6, scratch[0..]));

    // A wire map entry pointing outside the geometry.
    var out_of_range = wire;
    core.putLe16(out_of_range[core.ck_header_bytes..], 6);
    try expectEqual(
        core.err_invalid_state,
        core.validateWire(out_of_range[0..need], 4, 6, scratch[0..]),
    );

    // A wire physical state byte that names no lifecycle state.
    var bad_state = wire;
    const pb_offset = core.ck_header_bytes + 4 * core.ck_map_entry_bytes;
    bad_state[pb_offset + core.ck_pblock_state_offset] = 9;
    try expectEqual(
        core.err_invalid_state,
        core.validateWire(bad_state[0..need], 4, 6, scratch[0..]),
    );
}
