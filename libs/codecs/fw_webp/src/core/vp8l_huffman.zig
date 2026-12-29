//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! VP8L canonical prefix-code (Huffman) table builder and decoder.
//! Uses a compact two-level lookup table allocated from ScratchArena.

const std = @import("std");
const arena_mod = @import("arena.zig");
const bit_mod = @import("bit_reader.zig");

const ScratchArena = arena_mod.ScratchArena;
const LsbBitReader = bit_mod.LsbBitReader;

pub const HuffmanError = error{
    InvalidHuffmanTree,
    UnexpectedEof,
    ScratchExhausted,
};

pub const max_code_bits: usize = 15;
pub const root_bits: u5 = 8;
pub const root_size: usize = 1 << root_bits;
pub const root_mask: u32 = root_size - 1;

const indirect_flag: u8 = 0x80;

pub const Entry = packed struct(u32) {
    value: u24,
    bits: u8,
};

pub const HuffmanTable = struct {
    entries: []Entry = &.{},
    trivial_symbol: u16 = 0,
    is_trivial: bool = false,

    pub inline fn decode(self: *const HuffmanTable, reader: *LsbBitReader) HuffmanError!u16 {
        if (self.is_trivial) return self.trivial_symbol;
        const peek = reader.peekBits(root_bits);
        const entry = self.entries[peek];
        if ((entry.bits & indirect_flag) == 0) {
            if (entry.bits == 0) return error.InvalidHuffmanTree;
            try reader.consumeBits(@intCast(entry.bits));
            return @intCast(entry.value);
        }
        try reader.consumeBits(root_bits);
        const sub_bits: u6 = @intCast(entry.bits & 0x7F);
        const sub_idx = reader.peekBits(sub_bits);
        const sub_entry = self.entries[@as(usize, entry.value) + sub_idx];
        if (sub_entry.bits == 0) return error.InvalidHuffmanTree;
        try reader.consumeBits(@intCast(sub_entry.bits));
        return @intCast(sub_entry.value);
    }
};

pub const HuffmanGroup = struct {
    green: HuffmanTable = .{},
    red: HuffmanTable = .{},
    blue: HuffmanTable = .{},
    alpha: HuffmanTable = .{},
    dist: HuffmanTable = .{},
};

const code_length_code_order = [19]u8{
    17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
};

fn reverseBits(code: u32, len: u5) u32 {
    const rev16: u32 = @bitReverse(@as(u16, @truncate(code)));
    return rev16 >> @intCast(16 - @as(u5, len));
}

pub fn buildTable(code_lengths: []const u8, arena: *ScratchArena) HuffmanError!HuffmanTable {
    var counts: [max_code_bits + 1]u32 = @splat(0);
    var num_nonzero: u32 = 0;
    var single_sym: u16 = 0;

    for (code_lengths, 0..) |cl, sym| {
        if (cl == 0) continue;
        if (cl > max_code_bits) return error.InvalidHuffmanTree;
        counts[cl] += 1;
        num_nonzero += 1;
        single_sym = @intCast(sym);
    }

    if (num_nonzero == 0) return error.InvalidHuffmanTree;
    if (num_nonzero == 1) {
        return .{
            .entries = &.{},
            .trivial_symbol = single_sym,
            .is_trivial = true,
        };
    }

    var kraft: u32 = 0;
    for (1..max_code_bits + 1) |bits| {
        kraft += counts[bits] << @intCast(max_code_bits - bits);
    }
    if (kraft != (@as(u32, 1) << max_code_bits)) {
        return error.InvalidHuffmanTree;
    }

    var next_code: [max_code_bits + 1]u32 = @splat(0);
    var code: u32 = 0;
    for (1..max_code_bits + 1) |bits| {
        code = (code + counts[bits - 1]) << 1;
        next_code[bits] = code;
    }

    var sub_max_len: [root_size]u8 = @splat(0);
    var pass1_code = next_code;
    for (code_lengths) |cl| {
        if (cl == 0) continue;
        const c = pass1_code[cl];
        pass1_code[cl] += 1;
        if (cl > root_bits) {
            const rev = reverseBits(c, @intCast(cl));
            const low = rev & root_mask;
            if (cl > sub_max_len[low]) sub_max_len[low] = cl;
        }
    }

    var total_entries: usize = root_size;
    for (sub_max_len) |ml| {
        if (ml > root_bits) {
            total_entries += @as(usize, 1) << @intCast(ml - root_bits);
        }
    }

    const entries = try arena.alloc(Entry, total_entries);
    @memset(entries, .{ .value = 0, .bits = 0 });

    var sub_cursor: usize = root_size;
    for (0..root_size) |low| {
        const ml = sub_max_len[low];
        if (ml > root_bits) {
            const sub_bits: u8 = ml - root_bits;
            entries[low] = .{
                .value = @intCast(sub_cursor),
                .bits = indirect_flag | sub_bits,
            };
            sub_cursor += @as(usize, 1) << @intCast(sub_bits);
        }
    }

    var pass2_code = next_code;
    for (code_lengths, 0..) |cl, sym| {
        if (cl == 0) continue;
        const c = pass2_code[cl];
        pass2_code[cl] += 1;
        const rev = reverseBits(c, @intCast(cl));
        if (cl <= root_bits) {
            const step: usize = @as(usize, 1) << @intCast(cl);
            var idx: usize = rev;
            while (idx < root_size) : (idx += step) {
                entries[idx] = .{
                    .value = @intCast(sym),
                    .bits = cl,
                };
            }
        } else {
            const low: usize = rev & root_mask;
            const high: usize = rev >> root_bits;
            const root_entry = entries[low];
            const sub_base: usize = root_entry.value;
            const sub_bits: u5 = @intCast(root_entry.bits & 0x7F);
            const sub_len: usize = @as(usize, 1) << sub_bits;
            const rem_bits: u8 = cl - root_bits;
            const step: usize = @as(usize, 1) << @intCast(rem_bits);
            var idx: usize = high;
            while (idx < sub_len) : (idx += step) {
                entries[sub_base + idx] = .{
                    .value = @intCast(sym),
                    .bits = rem_bits,
                };
            }
        }
    }

    return .{
        .entries = entries,
        .trivial_symbol = 0,
        .is_trivial = false,
    };
}

pub fn readHuffmanCode(
    reader: *LsbBitReader,
    alphabet_size: usize,
    arena: *ScratchArena,
) HuffmanError!HuffmanTable {
    if (alphabet_size == 0) return error.InvalidHuffmanTree;

    const is_simple = try reader.readBit();
    if (is_simple == 1) {
        const num_symbols: u32 = (try reader.readBits(1)) + 1;
        const is_first_8bits = try reader.readBit();
        const sym0: u32 = try reader.readBits(if (is_first_8bits == 1) 8 else 1);
        if (sym0 >= alphabet_size) return error.InvalidHuffmanTree;

        if (num_symbols == 1) {
            return .{
                .entries = &.{},
                .trivial_symbol = @intCast(sym0),
                .is_trivial = true,
            };
        }

        const sym1: u32 = try reader.readBits(8);
        if (sym1 >= alphabet_size) return error.InvalidHuffmanTree;

        const entries = try arena.alloc(Entry, root_size);
        for (0..root_size) |i| {
            const sym: u24 = if ((i & 1) == 0) @intCast(sym0) else @intCast(sym1);
            entries[i] = .{ .value = sym, .bits = 1 };
        }
        return .{
            .entries = entries,
            .trivial_symbol = 0,
            .is_trivial = false,
        };
    }

    const num_code_lengths: usize = @as(usize, try reader.readBits(4)) + 4;
    if (num_code_lengths > code_length_code_order.len) return error.InvalidHuffmanTree;

    var cl_code_lengths: [19]u8 = @splat(0);
    for (0..num_code_lengths) |i| {
        cl_code_lengths[code_length_code_order[i]] = @intCast(try reader.readBits(3));
    }

    const max_alphabet_size: usize = 256 + 24 + 2048;
    const outer_saved = arena.mark();
    errdefer arena.rewind(outer_saved);

    if (alphabet_size > max_alphabet_size) return error.InvalidHuffmanTree;
    const code_lengths = try arena.allocZeroed(u8, alphabet_size);

    const cl_saved = arena.mark();
    const cl_table = try buildTable(&cl_code_lengths, arena);

    const use_max_symbol = try reader.readBit();
    var max_symbol: usize = alphabet_size;
    if (use_max_symbol == 1) {
        const length_nbits: u6 = @intCast(2 + 2 * (try reader.readBits(3)));
        const decoded_max: usize = 2 + @as(usize, try reader.readBits(length_nbits));
        if (decoded_max > alphabet_size) return error.InvalidHuffmanTree;
        max_symbol = decoded_max;
    }

    var prev_code_len: u8 = 8;
    var symbol: usize = 0;
    var remaining = max_symbol;

    while (symbol < alphabet_size) {
        if (remaining == 0) break;
        remaining -= 1;

        const code_len = try cl_table.decode(reader);
        if (code_len < 16) {
            code_lengths[symbol] = @intCast(code_len);
            symbol += 1;
            if (code_len != 0) prev_code_len = @intCast(code_len);
        } else {
            const use_prev = (code_len == 16);
            const slot: usize = code_len - 16;
            const extra_bits: u6 = switch (slot) {
                0 => 2,
                1 => 3,
                2 => 7,
                else => return error.InvalidHuffmanTree,
            };
            const repeat_offset: usize = switch (slot) {
                0, 1 => 3,
                2 => 11,
                else => return error.InvalidHuffmanTree,
            };
            const repeat = @as(usize, try reader.readBits(extra_bits)) + repeat_offset;
            if (symbol + repeat > alphabet_size) return error.InvalidHuffmanTree;
            const fill_val: u8 = if (use_prev) prev_code_len else 0;
            @memset(code_lengths[symbol .. symbol + repeat], fill_val);
            symbol += repeat;
        }
    }

    arena.rewind(cl_saved);
    const tbl = try buildTable(code_lengths, arena);
    if (tbl.is_trivial) {
        arena.rewind(outer_saved);
        return tbl;
    }

    // Compact table entries down to outer_saved so temporary code_lengths occupy 0 retained arena bytes.
    const count = tbl.entries.len;
    const src_bytes = std.mem.sliceAsBytes(tbl.entries);
    arena.rewind(outer_saved);
    const dst_entries = arena.alloc(Entry, count) catch unreachable;
    std.mem.copyForwards(u8, std.mem.sliceAsBytes(dst_entries), src_bytes);
    return .{
        .entries = dst_entries,
        .trivial_symbol = 0,
        .is_trivial = false,
    };
}

test "readHuffmanCode compacts arena with zero retained temporary code_lengths" {
    // Non-simple Huffman code stream:
    // is_simple=0 (1b), num_code_lengths=4 -> 0 (4b),
    // cl_code_lengths for order [17, 18, 0, 1] = [0, 0, 1, 1] (4 x 3b),
    // use_max_symbol=0 (1b), then 2 symbols of length 1 (code '1' for cl=1 x 2).
    // Bits (LSB-first):
    // 0 | 0000 | 000 000 001 001 | 0 | 1 1 = 20 bits:
    // byte0: 0b000_0000_0 = 0x00 (bits 0..7: 0, 0000, 000)
    // byte1: 0b01_001_000 = 0x48 (bits 8..15: 000, 001, 01)
    // byte2: 0b0000_1100 = 0x0C (bits 16..19: 0, 0, 1, 1) -> wait verify bit positions:
    // bit 0: 0 (is_simple)
    // bits 1..4: 0000 (num_code_lengths = 4)
    // bits 5..7: 000 (cl[17] = 0)
    // bits 8..10: 000 (cl[18] = 0)
    // bits 11..13: 001 (cl[0] = 1)
    // bits 14..16: 001 (cl[1] = 1)
    // bit 17: 0 (use_max_symbol = 0)
    // bit 18: 1 (sym 0 -> cl=1, canonical code for cl=1 is 1)
    // bit 19: 1 (sym 1 -> cl=1)
    const raw: u32 = (1 << 11) | (1 << 14) | (1 << 18) | (1 << 19);
    const bytes = [4]u8{
        @truncate(raw),
        @truncate(raw >> 8),
        @truncate(raw >> 16),
        @truncate(raw >> 24),
    };
    var reader = LsbBitReader.init(&bytes);
    var backing: [8192]u8 align(16) = undefined;
    var arena = ScratchArena.init(&backing);

    const mark_before = arena.mark();
    const tbl = try readHuffmanCode(&reader, 2, &arena);
    try std.testing.expect(!tbl.is_trivial);
    try std.testing.expectEqual(@as(usize, root_size), tbl.entries.len);
    // Retained arena bytes must equal exactly the final table (0 bytes leaked for code_lengths/cl_table).
    try std.testing.expectEqual(mark_before + tbl.entries.len * @sizeOf(Entry), arena.mark());
}
