// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host integration tests for `translate_eval_e2e` firmware runner and `TPAK` codec.

const std = @import("std");
const c = @import("mocks_part2_compat");
const te2e = @import("translate_e2e");

const k_test_trace_cap: usize = 16384;
const k_test_tpak_cap: usize = 65536;

const Te2eTraceSink = struct {
    buf: [k_test_trace_cap]u8 = @splat(0),
    len: usize = 0,
    overflowed: bool = false,
};

var s_arena: te2e.types.translate_e2e_arena_t = .{};
var s_tpak_buf: [k_test_tpak_cap]u8 = @splat(0);
var s_bad_buf: [k_test_tpak_cap]u8 = @splat(0);
var s_sink: Te2eTraceSink = .{};

fn testEmitSink(ctx: ?*anyopaque, bytes_opt: ?[*]const u8, len: usize) callconv(.c) void {
    const bytes = bytes_opt orelse return;
    const sink: *Te2eTraceSink = @ptrCast(@alignCast(ctx.?));
    if ((sink.len + len + 1) > sink.buf.len) {
        sink.overflowed = true;
        return;
    }
    @memcpy(sink.buf[sink.len .. sink.len + len], bytes[0..len]);
    sink.len += len;
    sink.buf[sink.len] = 0;
}

test "translate_eval_e2e: chapter suite and TRJC bit-exact restore" {
    @memset(std.mem.asBytes(&s_arena), 0);
    var report: te2e.types.translate_e2e_chapter_report_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, te2e.core.translate_e2e_run_chapter_suite(&s_arena, &report));
    try std.testing.expectEqual(@as(u8, 1), report.policy_verified);
    try std.testing.expectEqual(@as(u8, 1), report.checkpoint_bit_exact);
    try std.testing.expectEqual(@as(u32, 3), report.bubble_count);
    try std.testing.expectEqual(@as(u32, 1), report.furigana_dropped);
    try std.testing.expect(report.trn1_bytes > 0);
    try std.testing.expect(report.trn1_crc32 != 0);
    try std.testing.expect(report.weight_bytes_read > 0);
}

test "translate_eval_e2e: mini TPAK det->OCR->Marian trace emission" {
    @memset(std.mem.asBytes(&s_arena), 0);
    s_sink = .{};
    var tpak_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        te2e.fixture.translate_e2e_build_mini_tpak(
            &s_arena.pages[0],
            &s_arena.bubbles[0],
            &s_tpak_buf,
            s_tpak_buf.len,
            &tpak_len,
        ),
    );
    try std.testing.expect(tpak_len > @as(usize, te2e.types.k_te2e_tpak_header_bytes));

    var stats: te2e.types.translate_e2e_tpak_stats_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        te2e.core.translate_e2e_run_tpak(
            &s_tpak_buf,
            tpak_len,
            &s_arena.model_work,
            s_arena.model_work.len,
            testEmitSink,
            &s_sink,
            &stats,
        ),
    );
    try std.testing.expect(!s_sink.overflowed);
    try std.testing.expectEqual(@as(u32, 1), stats.page_count);
    try std.testing.expectEqual(@as(u32, 1), stats.bubble_count);
    try std.testing.expectEqual(@as(u32, 1), stats.furigana_dropped);
    try std.testing.expect(stats.weight_bytes_read > 0);

    const trace = s_sink.buf[0..s_sink.len];
    try std.testing.expect(std.mem.indexOf(u8, trace, "EMU_TRACE_BEGIN") != null);
    try std.testing.expect(std.mem.indexOf(u8, trace, "EMU_TRACE_END") != null);
    try std.testing.expect(std.mem.indexOf(u8, trace, "\"page_id\":\"ja_mini_01\"") != null);
    try std.testing.expect(
        std.mem.indexOf(
            u8,
            trace,
            "\"source_text\":\"\xE4\xBB\x8A\xE6\x97\xA5\xE3\x81\xAF\xE9\x9B\xA8\xE3\x81\xA7\xE3\x81\x99\"",
        ) != null,
    );
    try std.testing.expect(
        std.mem.indexOf(u8, trace, "\"english_text\":\"Today it is raining.\"") != null,
    );
    try std.testing.expect(std.mem.indexOf(u8, trace, "\"furigana_dropped\":1") != null);
}

test "translate_eval_e2e: corrupt and malformed TPAK rejection" {
    @memset(std.mem.asBytes(&s_arena), 0);
    var tpak_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        te2e.fixture.translate_e2e_build_mini_tpak(
            &s_arena.pages[0],
            &s_arena.bubbles[0],
            &s_tpak_buf,
            s_tpak_buf.len,
            &tpak_len,
        ),
    );

    var stats: te2e.types.translate_e2e_tpak_stats_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, te2e.core.translate_e2e_run_chapter_suite(null, null));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        te2e.core.translate_e2e_run_tpak(
            null,
            tpak_len,
            &s_arena.model_work,
            s_arena.model_work.len,
            testEmitSink,
            &s_sink,
            &stats,
        ),
    );

    // Truncated container rejects before emitting any trace output.
    s_sink = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        te2e.core.translate_e2e_run_tpak(
            &s_tpak_buf,
            12,
            &s_arena.model_work,
            s_arena.model_work.len,
            testEmitSink,
            &s_sink,
            &stats,
        ),
    );
    try std.testing.expectEqual(@as(usize, 0), s_sink.len);

    // Corrupt payload byte fails IEEE CRC-32 check.
    @memcpy(s_bad_buf[0..tpak_len], s_tpak_buf[0..tpak_len]);
    s_bad_buf[tpak_len - 1] ^= 0x5A;
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        te2e.core.translate_e2e_run_tpak(
            &s_bad_buf,
            tpak_len,
            &s_arena.model_work,
            s_arena.model_work.len,
            testEmitSink,
            &s_sink,
            &stats,
        ),
    );
    try std.testing.expectEqual(@as(usize, 0), s_sink.len);

    // Bad magic fails cleanly.
    @memcpy(s_bad_buf[0..tpak_len], s_tpak_buf[0..tpak_len]);
    s_bad_buf[0] ^= 0x01;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        te2e.core.translate_e2e_run_tpak(
            &s_bad_buf,
            tpak_len,
            &s_arena.model_work,
            s_arena.model_work.len,
            testEmitSink,
            &s_sink,
            &stats,
        ),
    );
    try std.testing.expectEqual(@as(usize, 0), s_sink.len);
}
