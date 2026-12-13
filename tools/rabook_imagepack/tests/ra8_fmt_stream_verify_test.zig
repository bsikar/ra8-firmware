//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Golden and fault tests for bounded two-spool JOF verification.
//! Exercises independent short-reading sources, anonymous-spool models,
//! seal/read/write faults, truncation, corruption, stability failure,
//! durable dump preservation, and two independent workspace bindings.

const std = @import("std");
const c = @import("c");

const k_test_image_cap: usize = 256;
const k_test_spool_cap: usize = 8192;
const k_test_work_cap: usize = 1048576;
const k_test_report_cap: usize = 4096;
const k_test_dump_cap: usize = 2048;
const k_test_short_read: usize = 5;
const k_test_scratch_at: usize = 4096;
const k_test_row_at: usize = 16384;

const test_png_path: [*:0]const u8 = if (@hasDecl(c, "RA8_FMT_TEST_PNG"))
    c.RA8_FMT_TEST_PNG
else
    "../../tests/fixtures/rabook_fixed_layout/OEBPS/images/page1.png";

const TestSource = struct {
    bytes: []const u8,
    extent: usize,
    max_chunk: usize = k_test_short_read,
    xor_offset: usize = std.math.maxInt(usize),
    xor_mask: u8 = 0,
    validate_calls: u32 = 0,
    fail_validate_call: u32 = 0,
};

const TestSpool = struct {
    bytes: [k_test_spool_cap]u8 = @splat(0),
    len: usize = 0,
    append_calls: u32 = 0,
    read_calls: u32 = 0,
    fail_append_call: u32 = 0,
    fail_read_call: u32 = 0,
    fail_seal: bool = false,
    sealed: bool = false,
};

const TestDump = struct {
    stage: [k_test_dump_cap]u8 = @splat(0),
    published: [k_test_dump_cap]u8 = @splat(0),
    stage_len: usize = 0,
    published_len: usize = 0,
    append_calls: u32 = 0,
    fail_append_call: u32 = 0,
    committed: bool = false,
    aborted: bool = false,
};

const TestReport = struct {
    bytes: [k_test_report_cap]u8 = @splat(0),
    len: usize = 0,
};

var s_work_a: [k_test_work_cap]u8 align(@alignOf(c.max_align_t)) = @splat(0);
var s_work_b: [k_test_work_cap]u8 align(@alignOf(c.max_align_t)) = @splat(0);
var s_image_a: [k_test_image_cap]u8 = @splat(0);
var s_image_b: [k_test_image_cap]u8 = @splat(0);

fn internalLog(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn loadFixture(path: [*:0]const u8, bytes: *[k_test_image_cap]u8) usize {
    const fd = c.open(path, c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    if (fd < 0) return 0;
    defer _ = c.close(fd);

    var len: usize = 0;
    while (len < k_test_image_cap) {
        const rc = c.read(fd, &bytes[len], k_test_image_cap - len);
        if (rc > 0) {
            len += @intCast(rc);
        } else {
            break;
        }
    }
    return len;
}

fn internalSourceRead(
    ctx: ?*anyopaque,
    offset: u64,
    bytes: [*c]u8,
    len: usize,
    got: [*c]usize,
) callconv(.c) c.ra8_err_t {
    const source: *const TestSource = @ptrCast(@alignCast(ctx.?));
    got.* = 0;
    if (offset >= source.extent) return c.k_ra8_ok;
    const off: usize = @intCast(offset);
    var take: usize = @min(source.extent - off, len);
    if (source.max_chunk != 0 and take > source.max_chunk) {
        take = source.max_chunk;
    }
    @memcpy(bytes[0..take], source.bytes[off .. off + take]);
    if (source.xor_mask != 0 and source.xor_offset >= off and source.xor_offset < (off + take)) {
        bytes[source.xor_offset - off] ^= source.xor_mask;
    }
    got.* = take;
    return c.k_ra8_ok;
}

fn internalSourceValidate(ctx: ?*anyopaque, expected_size: u64) callconv(.c) c.ra8_err_t {
    const source: *TestSource = @ptrCast(@alignCast(ctx.?));
    source.validate_calls += 1;
    if (expected_size != source.bytes.len or
        (source.fail_validate_call != 0 and source.validate_calls == source.fail_validate_call))
    {
        return c.k_ra8_err_validation_failed;
    }
    return c.k_ra8_ok;
}

fn makeSource(model: *TestSource) c.ra8_fmt_source_t {
    return .{
        .read_at = internalSourceRead,
        .validate = internalSourceValidate,
        .ctx = model,
        .size = model.bytes.len,
    };
}

fn internalSpoolAppend(ctx: ?*anyopaque, bytes: [*c]const u8, len: usize) callconv(.c) c.ra8_err_t {
    const spool: *TestSpool = @ptrCast(@alignCast(ctx.?));
    spool.append_calls += 1;
    if (spool.sealed or
        (spool.fail_append_call != 0 and spool.append_calls == spool.fail_append_call))
    {
        return c.k_ra8_fail;
    }
    if (len > (spool.bytes.len - spool.len)) return c.k_ra8_err_no_mem;
    @memcpy(spool.bytes[spool.len .. spool.len + len], bytes[0..len]);
    spool.len += len;
    return c.k_ra8_ok;
}

fn internalSpoolSeal(ctx: ?*anyopaque, expected_size: u64) callconv(.c) c.ra8_err_t {
    const spool: *TestSpool = @ptrCast(@alignCast(ctx.?));
    if (spool.fail_seal or expected_size != spool.len) return c.k_ra8_fail;
    spool.sealed = true;
    return c.k_ra8_ok;
}

fn internalSpoolRead(
    ctx: ?*anyopaque,
    offset: u64,
    bytes: [*c]u8,
    len: usize,
    got: [*c]usize,
) callconv(.c) c.ra8_err_t {
    const spool: *TestSpool = @ptrCast(@alignCast(ctx.?));
    spool.read_calls += 1;
    got.* = 0;
    if (!spool.sealed or (spool.fail_read_call != 0 and spool.read_calls == spool.fail_read_call)) {
        return c.k_ra8_fail;
    }
    if (offset >= spool.len) return c.k_ra8_ok;
    const off: usize = @intCast(offset);
    const take: usize = @min(spool.len - off, len);
    @memcpy(bytes[0..take], spool.bytes[off .. off + take]);
    got.* = take;
    return c.k_ra8_ok;
}

fn makeSpool(model: *TestSpool) c.ra8_fmt_spool_t {
    return .{
        .read_at = internalSpoolRead,
        .append = internalSpoolAppend,
        .seal = internalSpoolSeal,
        .ctx = model,
    };
}

fn internalDumpAppend(ctx: ?*anyopaque, bytes: [*c]const u8, len: usize) callconv(.c) c.ra8_err_t {
    const dump: *TestDump = @ptrCast(@alignCast(ctx.?));
    dump.append_calls += 1;
    if (dump.fail_append_call != 0 and dump.append_calls == dump.fail_append_call) {
        return c.k_ra8_fail;
    }
    if (len > (dump.stage.len - dump.stage_len)) return c.k_ra8_err_no_mem;
    @memcpy(dump.stage[dump.stage_len .. dump.stage_len + len], bytes[0..len]);
    dump.stage_len += len;
    return c.k_ra8_ok;
}

fn internalDumpCommit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const dump: *TestDump = @ptrCast(@alignCast(ctx.?));
    @memcpy(dump.published[0..dump.stage_len], dump.stage[0..dump.stage_len]);
    dump.published_len = dump.stage_len;
    dump.committed = true;
    dump.stage_len = 0;
    return c.k_ra8_ok;
}

fn internalDumpAbort(ctx: ?*anyopaque) callconv(.c) void {
    const dump: *TestDump = @ptrCast(@alignCast(ctx.?));
    dump.stage_len = 0;
    dump.aborted = true;
}

const s_dump_ops: c.ra8_fmt_transaction_ops_t = .{
    .append = internalDumpAppend,
    .commit = internalDumpCommit,
    .abort = internalDumpAbort,
};

fn internalReport(ctx: ?*anyopaque, bytes: [*c]const u8, len: usize) callconv(.c) c.ra8_err_t {
    const report: *TestReport = @ptrCast(@alignCast(ctx.?));
    if (len >= (report.bytes.len - report.len)) return c.k_ra8_err_no_mem;
    @memcpy(report.bytes[report.len .. report.len + len], bytes[0..len]);
    report.len += len;
    report.bytes[report.len] = 0;
    return c.k_ra8_ok;
}

fn makeWorkspace(
    arena: *[k_test_work_cap]u8,
    need: *const c.ra8_fmt_jof_verify_requirements_t,
) c.ra8_fmt_jof_verify_workspace_t {
    return .{
        .work = arena,
        .work_cap = k_test_work_cap,
        .webp_work = null,
        .webp_work_cap = 0,
        .band_tile = arena,
        .band_tile_cap = need.band_tile_bytes,
        .scratch = &arena[k_test_scratch_at],
        .scratch_cap = need.scratch_bytes,
        .row = &arena[k_test_row_at],
        .row_cap = need.row_bytes,
    };
}

fn invokeVerify(
    ref_source: *TestSource,
    got_source: *TestSource,
    need: *const c.ra8_fmt_jof_verify_requirements_t,
    arena: *[k_test_work_cap]u8,
    ref_spool: *TestSpool,
    got_spool: *TestSpool,
    dump: ?*TestDump,
    report: *TestReport,
) c.ra8_err_t {
    const ref_view = makeSource(ref_source);
    const got_view = makeSource(got_source);
    var ref_spool_view = makeSpool(ref_spool);
    var got_spool_view = makeSpool(got_spool);
    var workspace = makeWorkspace(arena, need);
    const report_view: c.ra8_fmt_sink_t = .{
        .write = internalReport,
        .ctx = report,
    };
    var transaction: c.ra8_fmt_transaction_t = .{
        .ops = &s_dump_ops,
        .ctx = dump,
    };
    return c.ra8_fmt_jof_verify_stream(
        &ref_view,
        &got_view,
        need,
        &workspace,
        &ref_spool_view,
        &got_spool_view,
        if (dump == null) null else &transaction,
        if (dump == null) null else "golden.ppm",
        &report_view,
    );
}

fn checkGoldenInstance(
    len: usize,
    need: *const c.ra8_fmt_jof_verify_requirements_t,
    arena: *[k_test_work_cap]u8,
    expected: []const u8,
) !void {
    var ref: TestSource = .{ .bytes = s_image_a[0..len], .extent = len };
    var got: TestSource = .{ .bytes = s_image_b[0..len], .extent = len };
    var ref_spool: TestSpool = .{};
    var got_spool: TestSpool = .{};
    var dump: TestDump = .{};
    var report: TestReport = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        invokeVerify(&ref, &got, need, arena, &ref_spool, &got_spool, &dump, &report),
    );
    try std.testing.expectEqual(k_test_short_read, ref.max_chunk);
    try std.testing.expectEqual(k_test_short_read, got.max_chunk);
    try std.testing.expect(dump.committed and !dump.aborted and dump.published_len == 781);
    try std.testing.expectEqualStrings("P5\n24 32\n255\n", dump.published[0..13]);
    try std.testing.expectEqualStrings(expected, report.bytes[0..report.len]);
}

test "JOF stream verify golden, source faults, spool faults, dump failure, and alias" {
    c.ra8_log_set_byte_sink(internalLog, null);
    const len = loadFixture(test_png_path, &s_image_a);
    try std.testing.expect(len != 0);
    @memcpy(s_image_b[0..len], s_image_a[0..len]);

    var req_model: TestSource = .{ .bytes = s_image_a[0..len], .extent = len };
    const req_source = makeSource(&req_model);
    var need: c.ra8_fmt_jof_verify_requirements_t =
        std.mem.zeroes(c.ra8_fmt_jof_verify_requirements_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fmt_jof_verify_requirements(&req_source, &need));
    try std.testing.expect(need.width == 24 and need.height == 32 and need.bpp == 1);

    // Golden round-trip across two independent workspaces.
    const expected =
        "verify: 24x32 bpp=1 | reference 1 tile | banded 1 tiles of 32 rows\n" ++
        "  wrote reassembled raster to golden.ppm (ok)\n" ++
        "verdict: ROUND-TRIP EXACT -- the produced file is correct (0 differing bytes)\n";
    try checkGoldenInstance(len, &need, &s_work_a, expected);
    try checkGoldenInstance(len, &need, &s_work_b, expected);
    try std.testing.expect(&s_work_a[0] != &s_work_b[0]);

    // Source truncation, corruption, and concurrent mutation.
    {
        var ref: TestSource = .{ .bytes = s_image_a[0..len], .extent = len / 2 };
        var got: TestSource = .{ .bytes = s_image_b[0..len], .extent = len };
        var ref_spool: TestSpool = .{};
        var got_spool: TestSpool = .{};
        var dump: TestDump = .{};
        var report: TestReport = .{};
        try std.testing.expect(
            invokeVerify(&ref, &got, &need, &s_work_a, &ref_spool, &got_spool, &dump, &report) != c.k_ra8_ok,
        );
        try std.testing.expect(dump.aborted and !dump.committed);
    }
    {
        var ref: TestSource = .{ .bytes = s_image_a[0..len], .extent = len };
        var got: TestSource = .{
            .bytes = s_image_b[0..len],
            .extent = len,
            .xor_offset = 16,
            .xor_mask = 0x40,
        };
        var ref_spool: TestSpool = .{};
        var got_spool: TestSpool = .{};
        var dump: TestDump = .{};
        var report: TestReport = .{};
        try std.testing.expect(
            invokeVerify(&ref, &got, &need, &s_work_a, &ref_spool, &got_spool, &dump, &report) != c.k_ra8_ok,
        );
        try std.testing.expect(dump.aborted and !dump.committed);
    }
    {
        var ref: TestSource = .{
            .bytes = s_image_a[0..len],
            .extent = len,
            .fail_validate_call = 2,
        };
        var got: TestSource = .{ .bytes = s_image_b[0..len], .extent = len };
        var ref_spool: TestSpool = .{};
        var got_spool: TestSpool = .{};
        var dump: TestDump = .{};
        var report: TestReport = .{};
        try std.testing.expectEqual(
            c.k_ra8_err_validation_failed,
            invokeVerify(&ref, &got, &need, &s_work_a, &ref_spool, &got_spool, &dump, &report),
        );
        try std.testing.expect(dump.aborted and !dump.committed);
    }

    // Spool append, seal, and read faults.
    for (0..3) |vector| {
        var ref: TestSource = .{ .bytes = s_image_a[0..len], .extent = len };
        var got: TestSource = .{ .bytes = s_image_b[0..len], .extent = len };
        var ref_spool: TestSpool = .{};
        var got_spool: TestSpool = .{};
        var dump: TestDump = .{};
        var report: TestReport = .{};
        if (vector == 0) {
            ref_spool.fail_append_call = 2;
        } else if (vector == 1) {
            ref_spool.fail_seal = true;
        } else {
            ref_spool.fail_read_call = 1;
        }
        try std.testing.expect(
            invokeVerify(&ref, &got, &need, &s_work_a, &ref_spool, &got_spool, &dump, &report) != c.k_ra8_ok,
        );
        try std.testing.expect(dump.aborted and !dump.committed);
    }

    // Dump failure preserves exact verdict and prior visible bytes.
    {
        var ref: TestSource = .{ .bytes = s_image_a[0..len], .extent = len };
        var got: TestSource = .{ .bytes = s_image_b[0..len], .extent = len };
        var ref_spool: TestSpool = .{};
        var got_spool: TestSpool = .{};
        var dump: TestDump = .{ .published_len = 3, .fail_append_call = 1 };
        @memcpy(dump.published[0..3], "old");
        var report: TestReport = .{};
        try std.testing.expectEqual(
            c.k_ra8_ok,
            invokeVerify(&ref, &got, &need, &s_work_a, &ref_spool, &got_spool, &dump, &report),
        );
        try std.testing.expect(dump.aborted and !dump.committed and dump.published_len == 3);
        try std.testing.expectEqualStrings("old", dump.published[0..3]);
        try std.testing.expect(std.mem.indexOf(u8, report.bytes[0..report.len], "golden.ppm (FAILED)\n") != null);
    }

    // Aliased source context rejected before any spool append.
    {
        var source_model: TestSource = .{ .bytes = s_image_a[0..len], .extent = len };
        const source = makeSource(&source_model);
        var ref_model: TestSpool = .{};
        var got_model: TestSpool = .{};
        var ref_spool = makeSpool(&ref_model);
        var got_spool = makeSpool(&got_model);
        var report_model: TestReport = .{};
        const report: c.ra8_fmt_sink_t = .{
            .write = internalReport,
            .ctx = &report_model,
        };
        var work = makeWorkspace(&s_work_a, &need);
        try std.testing.expectEqual(
            c.k_ra8_err_null_ptr,
            c.ra8_fmt_jof_verify_stream(
                &source,
                &source,
                &need,
                &work,
                &ref_spool,
                &got_spool,
                null,
                null,
                &report,
            ),
        );
        try std.testing.expect(ref_model.append_calls == 0 and got_model.append_calls == 0);
    }
}
