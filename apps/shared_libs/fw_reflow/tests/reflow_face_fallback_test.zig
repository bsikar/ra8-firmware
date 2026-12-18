// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Coverage-based fallback-face vectors for `reflow_render`
//! (`test_reflow_face_fallback.c` port).

const std = @import("std");
const c = @import("fw_reflow");

const k_ff_faces: usize = 4;
const k_ff_face_default: u8 = 0;
const k_ff_face_body: u8 = 1;
const k_ff_face_greek: u8 = 2;
const k_ff_face_last: u8 = 3;
const k_ff_cp_letter_a: i32 = 0x41;
const k_ff_cp_eacute: i32 = 0xE9;
const k_ff_cp_alpha: i32 = 0x391;
const k_ff_cp_omega: i32 = 0x3A9;
const k_ff_cp_alef: i32 = 0x5D0;
const k_ff_cp_cjk: i32 = 0x4E00;
const k_ff_cp_space: i32 = 0x20;
const k_ff_cp_zwsp: i32 = 0x200B;

const FaceFbProbe = struct {
    asked: [k_ff_faces]u8 = @splat(0),
    asks: u8 = 0,
};

var s_probe: FaceFbProbe = .{};

fn internalProbe(ctx: ?*const anyopaque, face_idx: u8, cp: i32) callconv(.c) bool {
    if (ctx) |ptr| {
        const rec: *FaceFbProbe = @ptrCast(@alignCast(@constCast(ptr)));
        if (face_idx < k_ff_faces) {
            rec.asked[face_idx] += 1;
            rec.asks += 1;
        }
    }
    return switch (cp) {
        k_ff_cp_letter_a => true,
        k_ff_cp_eacute => face_idx == k_ff_face_default,
        k_ff_cp_alpha => face_idx == k_ff_face_greek,
        k_ff_cp_omega => (face_idx == k_ff_face_greek) or (face_idx == k_ff_face_last),
        k_ff_cp_alef => face_idx == k_ff_face_last,
        else => false,
    };
}

fn probeReset() void {
    s_probe = .{};
}

test "reflow face fallback: the run's own face wins" {
    probeReset();
    try std.testing.expectEqual(
        k_ff_face_body,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_body, k_ff_cp_letter_a),
    );
    try std.testing.expectEqual(@as(u8, 1), s_probe.asks);
    try std.testing.expectEqual(@as(u8, 1), s_probe.asked[k_ff_face_body]);

    // The default face is a legitimate primary and takes the same short path.
    probeReset();
    try std.testing.expectEqual(
        k_ff_face_default,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_default, k_ff_cp_eacute),
    );
    try std.testing.expectEqual(@as(u8, 1), s_probe.asks);
}

test "reflow face fallback: default face, then registered order" {
    // The body face lacks e-acute; the default face carries it.
    probeReset();
    try std.testing.expectEqual(
        k_ff_face_default,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_body, k_ff_cp_eacute),
    );
    try std.testing.expectEqual(@as(u8, 2), s_probe.asks);
    try std.testing.expectEqual(@as(u8, 1), s_probe.asked[k_ff_face_body]);
    try std.testing.expectEqual(@as(u8, 1), s_probe.asked[k_ff_face_default]);

    // Neither the run's face nor the default carries Greek: face 2 does.
    probeReset();
    try std.testing.expectEqual(
        k_ff_face_greek,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_body, k_ff_cp_alpha),
    );
    try std.testing.expectEqual(@as(u8, 0), s_probe.asked[k_ff_face_last]);

    // Two faces carry omega; the lower index is taken.
    probeReset();
    try std.testing.expectEqual(
        k_ff_face_greek,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_body, k_ff_cp_omega),
    );

    // The run's own face is asked exactly once even when the scan walks past
    // its index: the k != primary arm of the scan decision.
    probeReset();
    try std.testing.expectEqual(
        k_ff_face_last,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_greek, k_ff_cp_alef),
    );
    try std.testing.expectEqual(@as(u8, 1), s_probe.asked[k_ff_face_greek]);
}

test "reflow face fallback: nothing covers it" {
    probeReset();
    try std.testing.expectEqual(
        k_ff_face_body,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_body, k_ff_cp_cjk),
    );
    try std.testing.expectEqual(@as(u8, k_ff_faces), s_probe.asks);
    for (0..k_ff_faces) |k| {
        try std.testing.expectEqual(@as(u8, 1), s_probe.asked[k]);
    }
}

test "reflow face fallback: guard arms" {
    // A blank code point must stay blank in its own face: never hunted.
    probeReset();
    try std.testing.expectEqual(
        k_ff_face_body,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_body, k_ff_cp_space),
    );
    try std.testing.expectEqual(@as(u8, 0), s_probe.asks);
    try std.testing.expectEqual(
        k_ff_face_body,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_face_body, k_ff_cp_zwsp),
    );
    try std.testing.expectEqual(@as(u8, 0), s_probe.asks);

    // A book with no embedded faces pays no coverage probe at all.
    try std.testing.expectEqual(
        k_ff_face_default,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, 1, k_ff_face_default, k_ff_cp_cjk),
    );
    try std.testing.expectEqual(@as(u8, 0), s_probe.asks);
    try std.testing.expectEqual(
        k_ff_face_default,
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, 0, k_ff_face_default, k_ff_cp_cjk),
    );
    try std.testing.expectEqual(@as(u8, 0), s_probe.asks);

    // No probe: fallback is disabled and the run keeps its face.
    try std.testing.expectEqual(
        k_ff_face_body,
        c.priv_reflow_render_pick_face(null, &s_probe, k_ff_faces, k_ff_face_body, k_ff_cp_cjk),
    );

    // An index past the face set is returned untouched rather than probed.
    try std.testing.expectEqual(
        @as(u8, k_ff_faces),
        c.priv_reflow_render_pick_face(internalProbe, &s_probe, k_ff_faces, k_ff_faces, k_ff_cp_letter_a),
    );
    try std.testing.expectEqual(@as(u8, 0), s_probe.asks);
}
