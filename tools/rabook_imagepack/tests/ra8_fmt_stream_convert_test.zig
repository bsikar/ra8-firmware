//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Allocation-free JOF converter workspace and transaction tests.
//! Drives the real firmware producer from a raw-fd fixture while the output
//! transaction is an injected bounded model.

const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");

const k_test_work_cap: u32 = 2097152;
const k_test_artifact_cap: usize = 4096;
const k_test_report_cap: usize = 512;
const k_test_golden_len: usize = 425;
const k_test_golden_fnv: u32 = 0x334543A7;
const k_test_fnv_offset: u32 = 2166136261;
const k_test_fnv_prime: u32 = 16777619;

const test_png_path: [*:0]const u8 = if (@hasDecl(c, "RA8_FMT_TEST_PNG"))
    c.RA8_FMT_TEST_PNG
else
    "../../tests/fixtures/rabook_fixed_layout/OEBPS/images/page1.png";

const TestTransaction = struct {
    stage: [k_test_artifact_cap]u8 = @splat(0),
    published: [k_test_artifact_cap]u8 = @splat(0),
    stage_len: usize = 0,
    published_len: usize = 0,
    append_calls: u32 = 0,
    fail_append_call: u32 = 0,
    fail_commit: bool = false,
    committed: bool = false,
    aborted: bool = false,
};

const TestReport = struct {
    bytes: [k_test_report_cap]u8 = @splat(0),
    len: usize = 0,
};

var s_work_a: [k_test_work_cap]u8 align(@alignOf(c.max_align_t)) = @splat(0);
var s_work_b: [k_test_work_cap]u8 align(@alignOf(c.max_align_t)) = @splat(0);

fn internalAppend(ctx: ?*anyopaque, bytes: [*c]const u8, len: usize) callconv(.c) c.ra8_err_t {
    const transaction: *TestTransaction = @ptrCast(@alignCast(ctx.?));
    transaction.append_calls += 1;
    if (transaction.fail_append_call != 0 and
        transaction.append_calls == transaction.fail_append_call)
    {
        return c.k_ra8_fail;
    }
    if (len > (transaction.stage.len - transaction.stage_len) or (bytes == null and len != 0)) {
        return c.k_ra8_err_invalid_size;
    }
    if (len != 0) {
        @memcpy(transaction.stage[transaction.stage_len .. transaction.stage_len + len], bytes[0..len]);
    }
    transaction.stage_len += len;
    return c.k_ra8_ok;
}

fn internalCommit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const transaction: *TestTransaction = @ptrCast(@alignCast(ctx.?));
    if (transaction.fail_commit) return c.k_ra8_fail;
    @memcpy(
        transaction.published[0..transaction.stage_len],
        transaction.stage[0..transaction.stage_len],
    );
    transaction.published_len = transaction.stage_len;
    transaction.committed = true;
    return c.k_ra8_ok;
}

fn internalAbort(ctx: ?*anyopaque) callconv(.c) void {
    const transaction: *TestTransaction = @ptrCast(@alignCast(ctx.?));
    transaction.stage_len = 0;
    transaction.aborted = true;
}

const s_transaction_ops: c.ra8_fmt_transaction_ops_t = .{
    .append = internalAppend,
    .commit = internalCommit,
    .abort = internalAbort,
};

fn internalReport(ctx: ?*anyopaque, bytes: [*c]const u8, len: usize) callconv(.c) c.ra8_err_t {
    const report: *TestReport = @ptrCast(@alignCast(ctx.?));
    if (len > (report.bytes.len - report.len) or (bytes == null and len != 0)) {
        return c.k_ra8_err_invalid_size;
    }
    if (len != 0) {
        @memcpy(report.bytes[report.len .. report.len + len], bytes[0..len]);
    }
    report.len += len;
    return c.k_ra8_ok;
}

fn initTransaction(state: *TestTransaction) c.ra8_fmt_transaction_t {
    state.* = .{};
    @memcpy(state.published[0..3], "old");
    state.published_len = 3;
    return .{
        .ops = &s_transaction_ops,
        .ctx = state,
    };
}

fn fnv1a(bytes: []const u8) u32 {
    var hash: u32 = k_test_fnv_offset;
    for (bytes) |b| {
        hash ^= b;
        hash *%= k_test_fnv_prime;
    }
    return hash;
}

fn makeWorkspace(bytes: *[k_test_work_cap]u8, cap: u32) c.ra8_fmt_jof_convert_workspace_t {
    return .{
        .work = bytes,
        .work_cap = cap,
        .webp_work = null,
        .webp_work_cap = 0,
    };
}

fn runConvert(
    source: *const c.ra8_fmt_source_t,
    requirements: *const c.ra8_fmt_jof_convert_requirements_t,
    workspace: *c.ra8_fmt_jof_convert_workspace_t,
    state: *TestTransaction,
) c.ra8_err_t {
    var transaction = initTransaction(state);
    var report_state: TestReport = .{};
    const report: c.ra8_fmt_sink_t = .{
        .write = internalReport,
        .ctx = &report_state,
    };
    return c.ra8_fmt_jof_convert_stream(
        source,
        requirements,
        workspace,
        &transaction,
        &report,
        "golden.jof",
    );
}

test "JOF stream convert golden bytes, short workspace, and fault preservation" {
    var source: internal.ra8_fmt_host_source_t = std.mem.zeroes(internal.ra8_fmt_host_source_t);
    source.fd = -1;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        internal.priv_fmt_host_source_open(test_png_path, 4096, &source),
    );
    defer internal.priv_fmt_host_source_close(&source);

    var requirements: c.ra8_fmt_jof_convert_requirements_t =
        std.mem.zeroes(c.ra8_fmt_jof_convert_requirements_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fmt_jof_convert_requirements(&source.source, &requirements),
    );
    try std.testing.expect(requirements.work_bytes != 0);
    try std.testing.expect(requirements.work_bytes <= k_test_work_cap);
    try std.testing.expect(&s_work_a[0] != &s_work_b[0]);

    // Two independent workspace bindings produce identical golden bytes.
    var first: TestTransaction = .{};
    var second: TestTransaction = .{};
    var workspace_a = makeWorkspace(&s_work_a, k_test_work_cap);
    var workspace_b = makeWorkspace(&s_work_b, k_test_work_cap);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        runConvert(&source.source, &requirements, &workspace_a, &first),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        runConvert(&source.source, &requirements, &workspace_b, &second),
    );
    try std.testing.expect(first.committed and second.committed and !first.aborted and !second.aborted);
    try std.testing.expectEqual(k_test_golden_len, first.published_len);
    try std.testing.expectEqual(k_test_golden_fnv, fnv1a(first.published[0..first.published_len]));
    try std.testing.expectEqual(first.published_len, second.published_len);
    try std.testing.expectEqualSlices(
        u8,
        first.published[0..first.published_len],
        second.published[0..second.published_len],
    );

    // One byte short of required work capacity aborts before any append.
    {
        var short_ws = makeWorkspace(&s_work_a, requirements.work_bytes - 1);
        var state: TestTransaction = .{};
        var transaction = initTransaction(&state);
        var report_state: TestReport = .{};
        const report: c.ra8_fmt_sink_t = .{
            .write = internalReport,
            .ctx = &report_state,
        };
        try std.testing.expectEqual(
            c.k_ra8_err_invalid_size,
            c.ra8_fmt_jof_convert_stream(
                &source.source,
                &requirements,
                &short_ws,
                &transaction,
                &report,
                "short.jof",
            ),
        );
        try std.testing.expect(state.aborted and !state.committed and state.append_calls == 0);
        try std.testing.expectEqualStrings("old", state.published[0..state.published_len]);
    }

    // Append and commit faults both abort and preserve prior visible content.
    {
        var workspace = makeWorkspace(&s_work_a, k_test_work_cap);
        var report_state: TestReport = .{};
        const report: c.ra8_fmt_sink_t = .{
            .write = internalReport,
            .ctx = &report_state,
        };
        var state: TestTransaction = .{};
        var transaction = initTransaction(&state);
        state.fail_append_call = 2;
        try std.testing.expectEqual(
            c.k_ra8_fail,
            c.ra8_fmt_jof_convert_stream(
                &source.source,
                &requirements,
                &workspace,
                &transaction,
                &report,
                "append.jof",
            ),
        );
        try std.testing.expect(state.aborted and !state.committed and state.append_calls == 2);
        try std.testing.expectEqualStrings("old", state.published[0..state.published_len]);

        transaction = initTransaction(&state);
        state.fail_commit = true;
        try std.testing.expectEqual(
            c.k_ra8_fail,
            c.ra8_fmt_jof_convert_stream(
                &source.source,
                &requirements,
                &workspace,
                &transaction,
                &report,
                "commit.jof",
            ),
        );
        try std.testing.expect(state.aborted and !state.committed and state.stage_len == 0);
        try std.testing.expectEqualStrings("old", state.published[0..state.published_len]);
    }
}
