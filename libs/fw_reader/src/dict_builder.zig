//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap `RAD1` compressed prefix trie compiler. Inserts arbitrary UTF-8
//! headwords into a static radix tree and serializes breadth-first with
//! sorted contiguous child arrays for O(log k) binary search and flash XIP.
//! Tag: [Ring 2 / App Lib] {World: NS}

const std = @import("std");
const fmt = @import("format.zig");
const dt = @import("dict_trie.zig");

/// Zero-heap offline/on-device `RAD1` compressed prefix trie compiler.
pub fn TrieBuilder(comptime max_nodes: usize, comptime max_label_bytes: usize) type {
    const k_none: u32 = 0xFFFF_FFFF;

    const BuildNode = struct {
        label_off: u32 = 0,
        label_len: u16 = 0,
        first_child: u32 = k_none,
        next_sibling: u32 = k_none,
        entry_idx: u32 = k_none,
    };

    return struct {
        const Self = @This();

        nodes: [max_nodes]BuildNode = @splat(.{}),
        node_count: u32 = 1,
        label_pool: [max_label_bytes]u8 = @splat(0),
        label_len: usize = 0,
        bfs_queue: [max_nodes]u32 = @splat(0),
        child_counts: [max_nodes]u16 = @splat(0),
        first_children: [max_nodes]u32 = @splat(0),
        child_scratch: [256]u32 = @splat(0),

        /// Compile `entries` into a contiguous `RAD1` binary blob in `out_blob`.
        pub fn build(
            self: *Self,
            language: dt.DictLanguage,
            case_fold_ascii: bool,
            entries: []const dt.DictEntry,
            out_blob: []u8,
        ) dt.DictError!usize {
            self.reset();
            for (entries, 0..) |entry, idx| {
                try self.insertEntry(entry.headword, @intCast(idx), case_fold_ascii);
            }
            return self.serialize(language, case_fold_ascii, entries, out_blob);
        }

        fn reset(self: *Self) void {
            self.nodes[0] = .{};
            self.node_count = 1;
            self.label_len = 0;
        }

        fn allocNode(self: *Self, label: []const u8) dt.DictError!u32 {
            if (self.node_count >= max_nodes) return error.NodePoolFull;
            if (self.label_len + label.len > max_label_bytes) return error.LabelPoolFull;
            const off: u32 = @intCast(self.label_len);
            @memcpy(self.label_pool[self.label_len .. self.label_len + label.len], label);
            self.label_len += label.len;
            const id = self.node_count;
            self.nodes[id] = .{
                .label_off = off,
                .label_len = @intCast(label.len),
            };
            self.node_count += 1;
            return id;
        }

        fn nodeLabel(self: *const Self, idx: u32) []const u8 {
            const n = self.nodes[idx];
            return self.label_pool[n.label_off .. n.label_off + n.label_len];
        }

        fn insertEntry(self: *Self, raw_key: []const u8, entry_idx: u32, case_fold: bool) dt.DictError!void {
            if (raw_key.len == 0) return error.EmptyKey;
            if (raw_key.len > 96) return error.KeyTooLong;
            var norm_buf: [96]u8 = undefined;
            const key = if (case_fold) blk: {
                for (raw_key, 0..) |b, i| norm_buf[i] = fmt.asciiLower(b);
                break :blk norm_buf[0..raw_key.len];
            } else raw_key;

            var cur: u32 = 0;
            var pos: usize = 0;
            while (pos < key.len) {
                const match_child = self.findChild(cur, key[pos]);
                if (match_child == k_none) {
                    const leaf = try self.allocNode(key[pos..]);
                    self.nodes[leaf].entry_idx = entry_idx;
                    self.nodes[leaf].next_sibling = self.nodes[cur].first_child;
                    self.nodes[cur].first_child = leaf;
                    return;
                }

                const label = self.nodeLabel(match_child);
                const rem = key[pos..];
                const common = commonPrefixLen(label, rem);
                if (common == label.len) {
                    pos += common;
                    cur = match_child;
                    continue;
                }

                try self.splitEdge(match_child, common, rem, entry_idx);
                return;
            }
            self.nodes[cur].entry_idx = entry_idx;
        }

        fn splitEdge(
            self: *Self,
            match_child: u32,
            common: usize,
            rem: []const u8,
            entry_idx: u32,
        ) dt.DictError!void {
            const label = self.nodeLabel(match_child);
            const split_id = try self.allocNode(label[common..]);
            self.nodes[split_id].first_child = self.nodes[match_child].first_child;
            self.nodes[split_id].entry_idx = self.nodes[match_child].entry_idx;

            self.nodes[match_child].label_len = @intCast(common);
            self.nodes[match_child].entry_idx = k_none;
            self.nodes[match_child].first_child = split_id;

            if (common == rem.len) {
                self.nodes[match_child].entry_idx = entry_idx;
                return;
            }
            const branch_id = try self.allocNode(rem[common..]);
            self.nodes[branch_id].entry_idx = entry_idx;
            self.nodes[branch_id].next_sibling = split_id;
            self.nodes[match_child].first_child = branch_id;
        }

        fn findChild(self: *const Self, parent: u32, first_byte: u8) u32 {
            var ch = self.nodes[parent].first_child;
            while (ch != k_none) {
                const lbl = self.nodeLabel(ch);
                if (lbl.len > 0 and lbl[0] == first_byte) return ch;
                ch = self.nodes[ch].next_sibling;
            }
            return k_none;
        }

        fn buildBfsOrder(self: *Self) usize {
            var q_head: usize = 0;
            var q_tail: usize = 0;
            self.bfs_queue[q_tail] = 0;
            q_tail += 1;

            while (q_head < q_tail) : (q_head += 1) {
                const u = self.bfs_queue[q_head];
                const cnt = self.collectSortedChildren(u);
                self.child_counts[q_head] = @intCast(cnt);
                self.first_children[q_head] = @intCast(q_tail);
                for (self.child_scratch[0..cnt]) |ch| {
                    self.bfs_queue[q_tail] = ch;
                    q_tail += 1;
                }
            }
            return q_tail;
        }

        fn serialize(
            self: *Self,
            language: dt.DictLanguage,
            case_fold_ascii: bool,
            entries: []const dt.DictEntry,
            out_blob: []u8,
        ) dt.DictError!usize {
            const total_nodes = self.buildBfsOrder();
            const edge_pool_off = dt.k_header_bytes + total_nodes * dt.k_node_bytes;

            var total_edge_bytes: usize = 0;
            var total_def_bytes: usize = 0;
            for (0..total_nodes) |i| {
                const n = self.nodes[self.bfs_queue[i]];
                total_edge_bytes += n.label_len;
                if (n.entry_idx != k_none) {
                    const e = entries[n.entry_idx];
                    total_def_bytes += 6 + @min(e.reading.len, 255) + @min(e.gloss.len, 65535);
                }
            }

            const def_pool_off = edge_pool_off + total_edge_bytes;
            const total_bytes = def_pool_off + total_def_bytes;
            if (total_bytes > out_blob.len) return error.OutputBufferTooSmall;

            self.writeNodesAndPools(total_nodes, edge_pool_off, def_pool_off, entries, out_blob);
            writeHeader(out_blob, language, case_fold_ascii, entries.len, total_nodes, edge_pool_off, def_pool_off, total_bytes);
            return total_bytes;
        }

        fn writeNodesAndPools(
            self: *const Self,
            total_nodes: usize,
            edge_pool_off: usize,
            def_pool_off: usize,
            entries: []const dt.DictEntry,
            out_blob: []u8,
        ) void {
            var cur_edge_off: usize = 0;
            var cur_def_off: usize = 0;

            for (0..total_nodes) |i| {
                const u = self.bfs_queue[i];
                const n = self.nodes[u];
                const lbl = self.nodeLabel(u);
                const node_pos = dt.k_header_bytes + i * dt.k_node_bytes;

                dt.writeU32Le(out_blob, node_pos, @intCast(cur_edge_off));
                dt.writeU16Le(out_blob, node_pos + 4, n.label_len);
                dt.writeU16Le(out_blob, node_pos + 6, self.child_counts[i]);
                dt.writeU32Le(out_blob, node_pos + 8, self.first_children[i]);

                if (lbl.len > 0) {
                    @memcpy(out_blob[edge_pool_off + cur_edge_off .. edge_pool_off + cur_edge_off + lbl.len], lbl);
                    cur_edge_off += lbl.len;
                }

                if (n.entry_idx != k_none) {
                    const e = entries[n.entry_idx];
                    const rlen = @min(e.reading.len, 255);
                    const glen = @min(e.gloss.len, 65535);
                    dt.writeU32Le(out_blob, node_pos + 12, @intCast(cur_def_off));
                    const dpos = def_pool_off + cur_def_off;
                    out_blob[dpos] = @backingInt(e.pos);
                    dt.writeU16Le(out_blob, dpos + 1, e.freq_rank);
                    out_blob[dpos + 3] = @intCast(rlen);
                    dt.writeU16Le(out_blob, dpos + 4, @intCast(glen));
                    @memcpy(out_blob[dpos + 6 .. dpos + 6 + rlen], e.reading[0..rlen]);
                    @memcpy(out_blob[dpos + 6 + rlen .. dpos + 6 + rlen + glen], e.gloss[0..glen]);
                    cur_def_off += 6 + rlen + glen;
                } else {
                    dt.writeU32Le(out_blob, node_pos + 12, dt.k_no_def);
                }
            }
        }

        fn collectSortedChildren(self: *Self, parent: u32) usize {
            var count: usize = 0;
            var ch = self.nodes[parent].first_child;
            while (ch != k_none and count < self.child_scratch.len) {
                self.child_scratch[count] = ch;
                count += 1;
                ch = self.nodes[ch].next_sibling;
            }
            var i: usize = 1;
            while (i < count) : (i += 1) {
                const key_node = self.child_scratch[i];
                const key_byte = self.nodeLabel(key_node)[0];
                var j: usize = i;
                while (j > 0 and self.nodeLabel(self.child_scratch[j - 1])[0] > key_byte) : (j -= 1) {
                    self.child_scratch[j] = self.child_scratch[j - 1];
                }
                self.child_scratch[j] = key_node;
            }
            return count;
        }
    };
}

fn writeHeader(
    out_blob: []u8,
    language: dt.DictLanguage,
    case_fold_ascii: bool,
    entry_count: usize,
    total_nodes: usize,
    edge_pool_off: usize,
    def_pool_off: usize,
    total_bytes: usize,
) void {
    @memcpy(out_blob[0..4], &dt.k_magic);
    dt.writeU16Le(out_blob, 4, dt.k_version);
    out_blob[6] = @backingInt(language);
    out_blob[7] = if (case_fold_ascii) 1 else 0;
    dt.writeU32Le(out_blob, 8, @intCast(entry_count));
    dt.writeU32Le(out_blob, 12, @intCast(total_nodes));
    dt.writeU32Le(out_blob, 16, @intCast(edge_pool_off));
    dt.writeU32Le(out_blob, 20, @intCast(def_pool_off));
    dt.writeU32Le(out_blob, 24, @intCast(total_bytes));
    const crc = dt.computeImageCrc(out_blob[0..total_bytes]);
    dt.writeU32Le(out_blob, 28, crc);
}

fn commonPrefixLen(a: []const u8, b: []const u8) usize {
    const limit = @min(a.len, b.len);
    var i: usize = 0;
    while (i < limit and a[i] == b[i]) : (i += 1) {}
    return i;
}

test "TrieBuilder compiles EN and JA dictionaries with CRC integrity and tap lookup" {
    const en_entries = [_]dt.DictEntry{
        .{ .headword = "ephemeral", .reading = "/i-fem-er-al/", .pos = .adjective, .freq_rank = 420, .gloss = "lasting for a very short time" },
        .{ .headword = "library", .reading = "/lai-brer-i/", .pos = .noun, .freq_rank = 180, .gloss = "a collection of books" },
        .{ .headword = "read", .reading = "/ri:d/", .pos = .verb, .freq_rank = 45, .gloss = "look at and comprehend written text" },
        .{ .headword = "reader", .reading = "/ri:-der/", .pos = .noun, .freq_rank = 210, .gloss = "a person or device that reads books" },
    };
    var builder: TrieBuilder(128, 2048) = .{};
    var blob: [4096]u8 = @splat(0);
    const len = try builder.build(.en, true, &en_entries, &blob);

    const dict = try dt.Dictionary.open(blob[0..len]);
    var def: dt.Definition = .{};
    try std.testing.expect(dict.lookupTap("\"Ephemeral,\"", &def));
    try std.testing.expectEqual(dt.PartOfSpeech.adjective, def.pos);
    try std.testing.expect(dict.lookupTap("libraries", &def));
    try std.testing.expect(dict.lookupTap("reading", &def));

    var matches: [4]dt.PrefixMatch = undefined;
    const found = dict.prefixSearch("read", &matches);
    try std.testing.expectEqual(@as(usize, 2), found);
    try std.testing.expectEqualStrings("read", matches[0].headword());
    try std.testing.expectEqualStrings("reader", matches[1].headword());

    blob[len - 1] ^= 0x01;
    try std.testing.expectError(error.CorruptCrc, dt.Dictionary.open(blob[0..len]));

    const ja_entries = [_]dt.DictEntry{
        .{ .headword = "日本", .reading = "にほん", .pos = .noun, .freq_rank = 20, .gloss = "Japan" },
        .{ .headword = "日本語", .reading = "にほんご", .pos = .noun, .freq_rank = 65, .gloss = "Japanese language" },
        .{ .headword = "食べる", .reading = "たべる", .pos = .verb, .freq_rank = 90, .gloss = "to eat" },
        .{ .headword = "読む", .reading = "よむ", .pos = .verb, .freq_rank = 85, .gloss = "to read" },
        .{ .headword = "美しい", .reading = "うつくしい", .pos = .adjective, .freq_rank = 140, .gloss = "beautiful" },
    };
    const ja_len = try builder.build(.ja, false, &ja_entries, &blob);
    const ja_dict = try dt.Dictionary.open(blob[0..ja_len]);
    try std.testing.expect(ja_dict.lookupTap("「日本語の本」", &def));
    try std.testing.expectEqualStrings("にほんご", def.reading);
    try std.testing.expect(ja_dict.lookupTap("食べます", &def));
    try std.testing.expectEqualStrings("たべる", def.reading);
    try std.testing.expect(ja_dict.lookupTap("読みました", &def));
    try std.testing.expectEqualStrings("よむ", def.reading);
    try std.testing.expect(ja_dict.lookupTap("美しく", &def));
}

test "inline dict_builder commonPrefixLen handles empty, partial, and identical slices" {
    try std.testing.expectEqual(@as(usize, 0), commonPrefixLen("", "abc"));
    try std.testing.expectEqual(@as(usize, 0), commonPrefixLen("xyz", "abc"));
    try std.testing.expectEqual(@as(usize, 4), commonPrefixLen("read", "reader"));
    try std.testing.expectEqual(@as(usize, 6), commonPrefixLen("reader", "reader"));
}
