// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `apps/shared_libs/fw_reflow/src/reflow_tokenize_entities.c`
//! (`test_reflow_entities.c` port).

const std = @import("std");
const c = @import("fw_reflow");

const k_t_entity_rows: usize = 253;
const k_t_cp_max: u32 = 0x10FFFF;

test "entity table invariants" {
    const rows = c.priv_reflow_tok_entity_count();
    try std.testing.expectEqual(k_t_entity_rows, rows);

    var prev: ?[:0]const u8 = null;
    for (0..rows) |i| {
        var name_ptr: [*]const u8 = undefined;
        var cp: u32 = 0;
        try std.testing.expect(c.priv_reflow_tok_entity_at(i, &name_ptr, &cp));
        const name = std.mem.span(@as([*:0]const u8, @ptrCast(name_ptr)));
        try std.testing.expect(name.len > 0);
        try std.testing.expect(name.len <= c.k_priv_entity_name_max);
        try std.testing.expect(cp > 0);
        try std.testing.expect(cp <= k_t_cp_max);
        if (prev) |p| {
            try std.testing.expectEqual(std.math.Order.lt, std.mem.order(u8, p, name));
        }
        prev = name;
    }

    var out_name: [*]const u8 = undefined;
    var out_cp: u32 = 0;
    try std.testing.expect(!c.priv_reflow_tok_entity_at(rows, &out_name, &out_cp));
}

test "every entity row is reachable" {
    const rows = c.priv_reflow_tok_entity_count();
    for (0..rows) |i| {
        var name_ptr: [*]const u8 = undefined;
        var want: u32 = 0;
        try std.testing.expect(c.priv_reflow_tok_entity_at(i, &name_ptr, &want));
        const name = std.mem.span(@as([*:0]const u8, @ptrCast(name_ptr)));
        var got: u32 = 0;
        try std.testing.expect(c.priv_reflow_tok_lookup_entity(name.ptr, name.len, &got));
        try std.testing.expectEqual(want, got);
    }
}

test "entity lookup" {
    var cp: u32 = 0;
    try std.testing.expect(c.priv_reflow_tok_lookup_entity("nbsp", 4, &cp));
    try std.testing.expectEqual(@as(u32, 0x00A0), cp);
    try std.testing.expect(c.priv_reflow_tok_lookup_entity("mdash", 5, &cp));
    try std.testing.expectEqual(@as(u32, 0x2014), cp);
    try std.testing.expect(c.priv_reflow_tok_lookup_entity("rsquo", 5, &cp));
    try std.testing.expectEqual(@as(u32, 0x2019), cp);
    try std.testing.expect(c.priv_reflow_tok_lookup_entity("hellip", 6, &cp));
    try std.testing.expectEqual(@as(u32, 0x2026), cp);
    try std.testing.expect(c.priv_reflow_tok_lookup_entity("thetasym", 8, &cp));
    try std.testing.expectEqual(@as(u32, 0x03D1), cp);

    // Case-sensitive in both directions.
    try std.testing.expect(c.priv_reflow_tok_lookup_entity("eacute", 6, &cp));
    try std.testing.expectEqual(@as(u32, 0x00E9), cp);
    try std.testing.expect(c.priv_reflow_tok_lookup_entity("Eacute", 6, &cp));
    try std.testing.expectEqual(@as(u32, 0x00C9), cp);
    try std.testing.expect(!c.priv_reflow_tok_lookup_entity("AMP", 3, &cp));

    // Rejects: empty, unknown, prefix of a real name, over the window bound.
    try std.testing.expect(!c.priv_reflow_tok_lookup_entity("nbsp", 0, &cp));
    try std.testing.expect(!c.priv_reflow_tok_lookup_entity("notaname", 8, &cp));
    try std.testing.expect(!c.priv_reflow_tok_lookup_entity("hell", 4, &cp));
    try std.testing.expect(!c.priv_reflow_tok_lookup_entity("thetasymbol", 11, &cp));
}

test "decode named references" {
    var cp: u32 = 0;
    var used: usize = 0;

    try std.testing.expect(c.priv_reflow_tok_decode_entity("&nbsp;x", 7, &cp, &used));
    try std.testing.expectEqual(@as(u32, 0x00A0), cp);
    try std.testing.expectEqual(@as(usize, 6), used);
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&eacute;", 8, &cp, &used));
    try std.testing.expectEqual(@as(u32, 0x00E9), cp);
    try std.testing.expectEqual(@as(usize, 8), used);
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&ldquo;", 7, &cp, &used));
    try std.testing.expectEqual(@as(u32, 0x201C), cp);

    // The five the tokenizer knew before this table.
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&amp;", 5, &cp, &used));
    try std.testing.expectEqual(@as(u32, '&'), cp);
    try std.testing.expectEqual(@as(usize, 5), used);
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&lt;", 4, &cp, &used));
    try std.testing.expectEqual(@as(u32, '<'), cp);
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&gt;", 4, &cp, &used));
    try std.testing.expectEqual(@as(u32, '>'), cp);
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&quot;", 6, &cp, &used));
    try std.testing.expectEqual(@as(u32, '"'), cp);
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&apos;", 6, &cp, &used));
    try std.testing.expectEqual(@as(u32, '\''), cp);

    // Numeric forms are untouched by this change.
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&#65;", 5, &cp, &used));
    try std.testing.expectEqual(@as(u32, 'A'), cp);
    try std.testing.expect(c.priv_reflow_tok_decode_entity("&#x41;", 6, &cp, &used));
    try std.testing.expectEqual(@as(u32, 'A'), cp);

    // Fail-open shapes.
    try std.testing.expect(!c.priv_reflow_tok_decode_entity("&nbsp", 5, &cp, &used));
    try std.testing.expect(!c.priv_reflow_tok_decode_entity("&;xx", 4, &cp, &used));
    try std.testing.expect(!c.priv_reflow_tok_decode_entity("&Nbsp;", 6, &cp, &used));
    try std.testing.expect(!c.priv_reflow_tok_decode_entity("&notaname;", 10, &cp, &used));
    // Name longer than the 12-byte window: no ';' is seen, so no match.
    try std.testing.expect(!c.priv_reflow_tok_decode_entity("&averylongname;", 15, &cp, &used));
}
