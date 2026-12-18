// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_face_select.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");

const k_face_fill_garbage: u8 = 0xA5;
const k_tfs_viewport_w: u16 = 600;
const k_tfs_viewport_h: u16 = 800;
const k_tfs_font_px: u16 = 16;
const k_tfs_body_color: u32 = 0x000000;
const k_tfs_link_color: u32 = 0x0000FF;
const k_tfs_blob_cap: usize = 65536;
const k_tfs_garbage: usize = 64;
const k_tfs_two_faces: u16 = 2;

var s_engine: c.reflow_t = std.mem.zeroes(c.reflow_t);
var s_blob: [k_tfs_blob_cap]u8 = @splat(0);
var s_garbage: [k_tfs_garbage]u8 = @splat(0);

const k_chapter =
    "<html><head><style>" ++
    "@font-face{font-family:Book;font-weight:normal;src:url(reg.ttf)}" ++
    "@font-face{font-family:Book;font-weight:bold;src:url(bold.ttf)}" ++
    ".bk{font-family:Book}" ++
    ".ot{font-family:Other}" ++
    "</style></head><body>" ++
    "<p class=\"bk\">R<b>B</b></p>" ++
    "<p class=\"ot\">U</p>" ++
    "<p>N</p>" ++
    "</body></html>";

fn internalTfsInit() !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            k_tfs_viewport_w,
            k_tfs_viewport_h,
            c.fixtureAhemPtr(),
            @intCast(c.k_fixture_ahem_len),
            k_tfs_font_px,
            k_tfs_body_color,
            k_tfs_link_color,
            &s_engine,
        ),
    );
}

fn internalTfsLayout() !void {
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_engine, k_chapter.ptr, k_chapter.len, &pages),
    );
}

fn internalTfsFaceOf(cp: i32) i32 {
    for (0..s_engine.glyph_count) |i| {
        if (s_engine.glyphs[i].cp == cp) {
            const shifted = @as(u32, s_engine.glyphs[i].style) >> @intCast(c.k_reflow_face_shift);
            return @intCast(shifted & @as(u32, @intCast(c.k_reflow_face_mask)));
        }
    }
    return -1;
}

fn internalTfsRegisterAllFaces() !void {
    for (0..s_engine.css.face_count) |ci| {
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.reflow_register_face(
                &s_engine,
                @intCast(ci),
                c.fixtureAhemPtr(),
                @intCast(c.k_fixture_ahem_len),
            ),
        );
    }
}

test "face_select: per-run routing + mcdc" {
    try internalTfsInit();

    try internalTfsLayout();
    try std.testing.expectEqual(k_tfs_two_faces, s_engine.css.face_count);
    try std.testing.expectEqual(@as(i32, 0), internalTfsFaceOf('R'));
    try std.testing.expectEqual(@as(i32, 0), internalTfsFaceOf('B'));
    try std.testing.expectEqual(@as(i32, 0), internalTfsFaceOf('U'));
    try std.testing.expectEqual(@as(i32, 0), internalTfsFaceOf('N'));

    try internalTfsRegisterAllFaces();
    try std.testing.expectEqual(@as(u8, k_tfs_two_faces), s_engine.face_count);
    try internalTfsLayout();

    const fr = internalTfsFaceOf('R');
    const fb = internalTfsFaceOf('B');
    const fu = internalTfsFaceOf('U');
    const fn_face = internalTfsFaceOf('N');
    try std.testing.expect(fr > 0);
    try std.testing.expect(fb > 0);
    try std.testing.expect(fr != fb);
    try std.testing.expectEqual(@as(i32, 0), fu);
    try std.testing.expectEqual(@as(i32, 0), fn_face);

    _ = c.reflow_close(&s_engine);
}

test "face_select: cache bypassed when faces registered" {
    try internalTfsInit();
    try internalTfsLayout();

    var n: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_serialize(&s_engine, k_chapter.ptr, k_chapter.len, &s_blob, s_blob.len, &n),
    );
    try std.testing.expect(n > 0);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_register_face(&s_engine, 0, c.fixtureAhemPtr(), @intCast(c.k_fixture_ahem_len)),
    );
    var n2: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.reflow_cache_serialize(&s_engine, k_chapter.ptr, k_chapter.len, &s_blob, s_blob.len, &n2),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.reflow_cache_load(&s_engine, k_chapter.ptr, k_chapter.len, &s_blob, n),
    );

    _ = c.reflow_close(&s_engine);
}

test "face_select: register_face validation + cap" {
    try internalTfsInit();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_register_face(null, 0, c.fixtureAhemPtr(), @intCast(c.k_fixture_ahem_len)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_register_face(&s_engine, 0, null, @intCast(c.k_fixture_ahem_len)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.reflow_register_face(&s_engine, 0, c.fixtureAhemPtr(), @as(usize, c.k_reflow_min_font_bytes) - 1),
    );

    @memset(&s_garbage, k_face_fill_garbage);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.reflow_register_face(&s_engine, 0, &s_garbage, s_garbage.len),
    );
    try std.testing.expectEqual(@as(u8, 0), s_engine.face_count);

    for (0..@as(usize, c.k_reflow_max_faces)) |k| {
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.reflow_register_face(
                &s_engine,
                @intCast(k),
                c.fixtureAhemPtr(),
                @intCast(c.k_fixture_ahem_len),
            ),
        );
    }
    try std.testing.expectEqual(@as(u8, c.k_reflow_max_faces), s_engine.face_count);
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.reflow_register_face(&s_engine, 0, c.fixtureAhemPtr(), @intCast(c.k_fixture_ahem_len)),
    );

    _ = c.reflow_close(&s_engine);
}
