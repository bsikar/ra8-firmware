//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `apps/board/stand_alone/photo_booth` effects and state machine.

const std = @import("std");
const booth = @import("booth_state");
const effects = booth.effects;

test "effect cycle wraps cleanly across all 8 effects" {
    var fx: effects.Effect = .normal;
    for (0..effects.Effect.count) |_| {
        _ = fx.label();
        fx = fx.next();
    }
    try std.testing.expectEqual(effects.Effect.normal, fx);
}

test "yuvToRgb and grayscale/invert effects behave deterministically" {
    const white = effects.yuvToRgb(235, 128, 128);
    try std.testing.expect(white.r >= 250 and white.g >= 250 and white.b >= 250);
    const inv = effects.applyPixelEffect(white, .invert, 0, 0, 16, 16);
    try std.testing.expectEqual(@as(u8, 0), inv.r);

    const gray = effects.applyPixelEffect(.{ .r = 200, .g = 40, .b = 20 }, .grayscale, 1, 1, 16, 16);
    try std.testing.expectEqual(gray.r, gray.g);
    try std.testing.expectEqual(gray.g, gray.b);
}

test "sepia posterize dither and frame_border alter target pixels cleanly" {
    const sample = effects.Rgb{ .r = 180, .g = 120, .b = 90 };
    const sep = effects.applyPixelEffect(sample, .sepia, 5, 5, 64, 64);
    try std.testing.expect(sep.r >= sep.g and sep.g >= sep.b);

    const post = effects.applyPixelEffect(.{ .r = 0xAB, .g = 0x7E, .b = 0x3F }, .posterize, 0, 0, 64, 64);
    try std.testing.expectEqual(@as(u8, 0x80), post.r);
    try std.testing.expectEqual(@as(u8, 0x40), post.g);
    try std.testing.expectEqual(@as(u8, 0x00), post.b);

    const edge = effects.applyPixelEffect(.{ .r = 10, .g = 10, .b = 10 }, .frame_border, 2, 2, 64, 64);
    try std.testing.expectEqual(@as(u8, 240), edge.r);
    const center = effects.applyPixelEffect(.{ .r = 10, .g = 10, .b = 10 }, .frame_border, 20, 20, 64, 64);
    try std.testing.expectEqual(@as(u8, 10), center.r);
}

test "renderUyvyToRgb565 supports mirror and non-zero strides" {
    const w: u16 = 8;
    const h: u16 = 4;
    const stride = w * 2;
    var src: [h * stride]u8 = @splat(128);
    effects.fillTestPatternUyvy(&src, w, h, stride, 3);
    // Highlight column 0 bright, column 7 dark
    src[1] = 235;
    src[15] = 16;

    var normal_fb: [h * w]u16 = @splat(0);
    var mirror_fb: [h * w]u16 = @splat(0);
    effects.renderUyvyToRgb565(&src, w, h, stride, &normal_fb, w, h, w, .normal);
    effects.renderUyvyToRgb565(&src, w, h, stride, &mirror_fb, w, h, w, .mirror);
    try std.testing.expect(normal_fb[0] > normal_fb[w - 1]);
    try std.testing.expectEqual(normal_fb[0], mirror_fb[w - 1]);
}

test "applyEffectToUyvy transforms UYVY stream for JPEG export" {
    const w: u16 = 16;
    const h: u16 = 4;
    const stride = w * 2;
    var src: [h * stride]u8 = @splat(0);
    var dst: [h * stride]u8 = @splat(0);
    effects.fillTestPatternUyvy(&src, w, h, stride, 1);
    effects.applyEffectToUyvy(&src, &dst, w, h, stride, .grayscale);
    // Grayscale chroma converges tightly around neutral 128
    try std.testing.expect(@abs(@as(i16, dst[0]) - 128) <= 4);
    try std.testing.expect(@abs(@as(i16, dst[2]) - 128) <= 4);
}

test "photo mode countdown triggers capture and returns to viewfinder after review" {
    var st = booth.BoothState{};
    try std.testing.expectEqual(booth.TickAction.none, st.handleInput(.shutter));
    try std.testing.expectEqual(booth.RunState.countdown, st.run_state);
    try std.testing.expectEqual(booth.TickAction.none, st.handleInput(.tick));
    try std.testing.expectEqual(booth.TickAction.none, st.handleInput(.tick));
    try std.testing.expectEqual(booth.TickAction.capture_photo, st.handleInput(.tick));

    st.recordEncodedPhoto(14_200);
    try std.testing.expectEqual(@as(u32, 1), st.photo_count);
    try std.testing.expectEqual(@as(u32, 14_200), st.last_jpeg_bytes);
    try std.testing.expectEqual(booth.RunState.review, st.run_state);

    var final_act: booth.TickAction = .none;
    for (0..booth.k_review_ticks) |_| {
        final_act = st.handleInput(.tick);
    }
    try std.testing.expectEqual(booth.TickAction.finish_review, final_act);
    try std.testing.expectEqual(booth.RunState.viewfinder, st.run_state);
}

test "video mode starts recording emits per-tick frames and stops cleanly" {
    var st = booth.BoothState{};
    _ = st.handleInput(.next_effect);
    try std.testing.expectEqual(effects.Effect.grayscale, st.effect);
    _ = st.handleInput(.toggle_mode);
    try std.testing.expectEqual(booth.CaptureMode.video, st.mode);

    try std.testing.expectEqual(booth.TickAction.record_video_frame, st.handleInput(.shutter));
    try std.testing.expectEqual(booth.RunState.recording, st.run_state);
    try std.testing.expectEqual(@as(u32, 1), st.video_clip_count);

    try std.testing.expectEqual(booth.TickAction.record_video_frame, st.handleInput(.tick));
    st.recordEncodedVideoFrame(9_800);
    try std.testing.expectEqual(@as(u32, 1), st.video_frames_in_clip);
    try std.testing.expectEqual(@as(u32, 9_800), st.total_encoded_bytes);

    try std.testing.expectEqual(booth.TickAction.none, st.handleInput(.shutter));
    try std.testing.expectEqual(booth.RunState.review, st.run_state);
}

test "mode toggle while recording safely returns to viewfinder" {
    var st = booth.BoothState{};
    _ = st.handleInput(.toggle_mode);
    _ = st.handleInput(.shutter);
    try std.testing.expectEqual(booth.RunState.recording, st.run_state);
    _ = st.handleInput(.toggle_mode);
    try std.testing.expectEqual(booth.CaptureMode.photo, st.mode);
    try std.testing.expectEqual(booth.RunState.viewfinder, st.run_state);
}

test "fillTestPatternUyvy handles zero dimensions and max u32 tick without panicking" {
    var buf: [32]u8 = @splat(0xAA);
    effects.fillTestPatternUyvy(&buf, 0, 0, 0, 0);
    effects.fillTestPatternUyvy(&buf, 8, 0, 16, 0);
    effects.fillTestPatternUyvy(&buf, 0, 4, 16, 0);
    try std.testing.expectEqual(@as(u8, 0xAA), buf[0]);

    effects.fillTestPatternUyvy(&buf, 4, 4, 8, std.math.maxInt(u32));
    try std.testing.expect(buf[1] >= 40 and buf[1] <= 220);
}

test "renderUyvyToRgb565 and applyEffectToUyvy guard short buffers and odd widths" {
    var src_small: [6]u8 = @splat(128);
    var dst_small: [6]u8 = @splat(0x55);
    var fb_small: [2]u16 = @splat(0x1234);
    // Odd width 3 requires 8-byte UYVY macropixel row; 6 bytes must be rejected without OOB.
    effects.renderUyvyToRgb565(&src_small, 3, 1, 6, &fb_small, 2, 1, 2, .normal);
    try std.testing.expectEqual(@as(u16, 0x1234), fb_small[0]);
    effects.applyEffectToUyvy(&src_small, &dst_small, 3, 1, 6, .mirror);
    try std.testing.expectEqual(@as(u8, 0x55), dst_small[0]);

    // Valid source but undersized dst framebuffer must be ignored safely.
    var src_ok: [8]u8 = @splat(128);
    var fb_short: [1]u16 = @splat(0x9999);
    effects.renderUyvyToRgb565(&src_ok, 4, 1, 8, &fb_short, 4, 1, 4, .normal);
    try std.testing.expectEqual(@as(u16, 0x9999), fb_short[0]);

    // Frame border near u16 max must not overflow.
    const border_px = effects.applyPixelEffect(.{ .r = 1, .g = 2, .b = 3 }, .frame_border, std.math.maxInt(u16), std.math.maxInt(u16), std.math.maxInt(u16), std.math.maxInt(u16));
    try std.testing.expectEqual(@as(u8, 240), border_px.r);
}

test "mode toggle during countdown returns to viewfinder without firing photo capture" {
    var st = booth.BoothState{};
    try std.testing.expectEqual(booth.TickAction.none, st.handleInput(.shutter));
    try std.testing.expectEqual(booth.RunState.countdown, st.run_state);

    try std.testing.expectEqual(booth.TickAction.none, st.handleInput(.toggle_mode));
    try std.testing.expectEqual(booth.CaptureMode.video, st.mode);
    try std.testing.expectEqual(booth.RunState.viewfinder, st.run_state);
    try std.testing.expectEqual(@as(u8, 0), st.countdown_remaining);
    try std.testing.expectEqual(booth.TickAction.none, st.handleInput(.tick));
}
