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

    const saved = arena.mark();
    const cl_table = try buildTable(&cl_code_lengths, arena);

    const use_max_symbol = try reader.readBit();
    var max_symbol: usize = alphabet_size;
    if (use_max_symbol == 1) {
        const length_nbits: u6 = @intCast(2 + 2 * (try reader.readBits(3)));
        const decoded_max: usize = 2 + @as(usize, try reader.readBits(length_nbits));
        if (decoded_max > alphabet_size) {
            arena.rewind(saved);
            return error.InvalidHuffmanTree;
        }
        max_symbol = decoded_max;
    }

    var lengths_stack: [256 + 24 + 2048]u8 = @splat(0);
    if (alphabet_size > lengths_stack.len) {
        arena.rewind(saved);
        return error.InvalidHuffmanTree;
    }
    const code_lengths = lengths_stack[0..alphabet_size];

    var prev_code_len: u8 = 8;
    var symbol: usize = 0;
    var remaining = max_symbol;

    while (symbol < alphabet_size) {
        if (remaining == 0) break;
        remaining -= 1;

        const code_len = cl_table.decode(reader) catch |e| {
            arena.rewind(saved);
            return e;
        };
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
                else => {
                    arena.rewind(saved);
                    return error.InvalidHuffmanTree;
                },
            };
            const repeat_offset: usize = switch (slot) {
                0, 1 => 3,
                2 => 11,
                else => {
                    arena.rewind(saved);
                    return error.InvalidHuffmanTree;
                },
            };
            const repeat = @as(usize, reader.readBits(extra_bits) catch |e| {
                arena.rewind(saved);
                return e;
            }) + repeat_offset;
            if (symbol + repeat > alphabet_size) {
                arena.rewind(saved);
                return error.InvalidHuffmanTree;
            }
            const fill_val: u8 = if (use_prev) prev_code_len else 0;
            @memset(code_lengths[symbol .. symbol + repeat], fill_val);
            symbol += repeat;
        }
    }

    arena.rewind(saved);
    return buildTable(code_lengths, arena);
}
