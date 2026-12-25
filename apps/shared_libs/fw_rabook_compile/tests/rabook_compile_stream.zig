const std = @import("std");
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");
const rc = @import("fw_rabook_compile");
const fix = @import("rabook_compile_test_fixture");
const testing = std.testing;

var s_fixture: fix.ra8_test_rabook_fixture_t = std.mem.zeroes(fix.ra8_test_rabook_fixture_t);

const RabookStreamIo = struct {
    read_data: ?[*]const u8 = null,
    write_data: ?[*]u8 = null,
    read_len: u32 = 0,
    write_cap: u32 = 0,
    write_used: u32 = 0,
    read_calls: u32 = 0,
    write_calls: u32 = 0,
    max_read: u32 = 0,
    short_read: bool = false,
    short_write: bool = false,
};

fn internalLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn internalStreamRead(
    opaque_ptr: ?*anyopaque,
    offset: u32,
    dst: [*c]u8,
    requested: u32,
    out_read: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const io: *RabookStreamIo = @ptrCast(@alignCast(opaque_ptr.?));
    io.read_calls += 1;
    if (requested > io.max_read) {
        io.max_read = requested;
    }
    if (offset > io.read_len or requested > (io.read_len - offset)) {
        out_read.* = 0;
        return fw_core.err.k_ra8_err_invalid_size;
    }
    var delivered = requested;
    if (io.short_read and requested != 0) {
        delivered -= 1;
        io.short_read = false;
    }
    if (delivered > 0) {
        @memcpy(dst[0..delivered], io.read_data.?[offset .. offset + delivered]);
    }
    out_read.* = delivered;
    return fw_core.err.k_ra8_ok;
}

fn internalStreamWrite(
    opaque_ptr: ?*anyopaque,
    src: [*c]const u8,
    requested: u32,
    out_written: [*c]u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const io: *RabookStreamIo = @ptrCast(@alignCast(opaque_ptr.?));
    io.write_calls += 1;
    if (requested > (io.write_cap - io.write_used)) {
        out_written.* = 0;
        return fw_core.err.k_ra8_err_invalid_size;
    }
    var delivered = requested;
    if (io.short_write and requested != 0) {
        delivered -= 1;
        io.short_write = false;
    }
    if (delivered > 0) {
        @memcpy(io.write_data.?[io.write_used .. io.write_used + delivered], src[0..delivered]);
    }
    io.write_used += delivered;
    out_written.* = delivered;
    return fw_core.err.k_ra8_ok;
}

test "rabook_compile: external stream == memory blob" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var ctx: rc.fw_rabook_ctx_t = std.mem.zeroes(rc.fw_rabook_ctx_t);
    var rt: fix.ra8_test_rabook_roundtrip_t = std.mem.zeroes(fix.ra8_test_rabook_roundtrip_t);
    fix.ra8_test_rabook_init(&s_fixture, &ctx);
    fix.ra8_test_rabook_populate(&s_fixture, &ctx, &rt, false);

    var mem_blob: ?[*]const u8 = null;
    var mem_len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_finalize(&ctx, &mem_blob, &mem_len));
    const mem_bytes: [*]const u8 = @ptrCast(mem_blob.?);
    @memcpy(s_fixture.expected[0..mem_len], mem_bytes[0..mem_len]);

    var io: RabookStreamIo = .{
        .write_data = &s_fixture.stream_out,
        .write_cap = @intCast(@sizeOf(@TypeOf(s_fixture.stream_out))),
    };
    var stream_len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_finalize_stream(
        &ctx,
        null,
        null,
        internalStreamWrite,
        &io,
        null,
        0,
        &stream_len,
    ));
    try testing.expectEqual(mem_len, stream_len);
    try testing.expectEqualSlices(u8, s_fixture.expected[0..stream_len], s_fixture.stream_out[0..stream_len]);

    fix.ra8_test_rabook_init(&s_fixture, &ctx);
    rt = std.mem.zeroes(fix.ra8_test_rabook_roundtrip_t);
    fix.ra8_test_rabook_populate(&s_fixture, &ctx, &rt, true);
    io = .{
        .read_data = &s_fixture.external_pool,
        .write_data = &s_fixture.stream_out,
        .read_len = 2,
        .write_cap = @intCast(@sizeOf(@TypeOf(s_fixture.stream_out))),
    };
    var scratch: [1]u8 = @splat(0);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_finalize_stream(
        &ctx,
        internalStreamRead,
        &io,
        internalStreamWrite,
        &io,
        &scratch,
        @intCast(scratch.len),
        &stream_len,
    ));
    try testing.expectEqual(mem_len, stream_len);
    try testing.expectEqualSlices(u8, s_fixture.expected[0..stream_len], s_fixture.stream_out[0..stream_len]);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_fixture.stream_out, @intCast(stream_len)));
    try testing.expectEqual(@as(u32, 1), io.max_read);
    try testing.expectEqual(@as(u32, 4), io.read_calls);
    try testing.expect(io.write_calls > 1);
}

test "rabook_compile: short stream read/write rejected" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var ctx: rc.fw_rabook_ctx_t = std.mem.zeroes(rc.fw_rabook_ctx_t);
    var rt: fix.ra8_test_rabook_roundtrip_t = std.mem.zeroes(fix.ra8_test_rabook_roundtrip_t);
    fix.ra8_test_rabook_init(&s_fixture, &ctx);
    fix.ra8_test_rabook_populate(&s_fixture, &ctx, &rt, true);
    var scratch: [2]u8 = @splat(0);
    var out_len: u32 = std.math.maxInt(u32);

    var io: RabookStreamIo = .{
        .read_data = &s_fixture.external_pool,
        .write_data = &s_fixture.stream_out,
        .read_len = 2,
        .write_cap = @intCast(@sizeOf(@TypeOf(s_fixture.stream_out))),
        .short_read = true,
    };
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_finalize_stream(
        &ctx,
        internalStreamRead,
        &io,
        internalStreamWrite,
        &io,
        &scratch,
        @intCast(scratch.len),
        &out_len,
    ));
    try testing.expectEqual(std.math.maxInt(u32), out_len);
    try testing.expectEqual(@as(u32, 0), io.write_calls);

    io = .{
        .read_data = &s_fixture.external_pool,
        .write_data = &s_fixture.stream_out,
        .read_len = 2,
        .write_cap = @intCast(@sizeOf(@TypeOf(s_fixture.stream_out))),
        .short_write = true,
    };
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_finalize_stream(
        &ctx,
        internalStreamRead,
        &io,
        internalStreamWrite,
        &io,
        &scratch,
        @intCast(scratch.len),
        &out_len,
    ));
    try testing.expectEqual(std.math.maxInt(u32), out_len);
    try testing.expectEqual(@as(u32, 1), io.read_calls);
    try testing.expectEqual(@as(u32, 1), io.write_calls);
}

test "rabook_compile: null stream writer rejected" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var ctx: rc.fw_rabook_ctx_t = std.mem.zeroes(rc.fw_rabook_ctx_t);
    fix.ra8_test_rabook_init(&s_fixture, &ctx);
    var out_len: u32 = std.math.maxInt(u32);
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rc.fw_rabook_finalize_stream(
        &ctx,
        null,
        null,
        null,
        null,
        null,
        0,
        &out_len,
    ));
    try testing.expectEqual(std.math.maxInt(u32), out_len);
}

test "rabook_compile: stream destination exhaustion" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var ctx: rc.fw_rabook_ctx_t = std.mem.zeroes(rc.fw_rabook_ctx_t);
    var rt: fix.ra8_test_rabook_roundtrip_t = std.mem.zeroes(fix.ra8_test_rabook_roundtrip_t);
    fix.ra8_test_rabook_init(&s_fixture, &ctx);
    fix.ra8_test_rabook_populate(&s_fixture, &ctx, &rt, true);

    var io: RabookStreamIo = .{
        .read_data = &s_fixture.external_pool,
        .write_data = &s_fixture.stream_out,
        .read_len = 2,
        .write_cap = 1,
    };
    var scratch: [2]u8 = @splat(0);
    var out_len: u32 = std.math.maxInt(u32);
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_finalize_stream(
        &ctx,
        internalStreamRead,
        &io,
        internalStreamWrite,
        &io,
        &scratch,
        @intCast(scratch.len),
        &out_len,
    ));
    try testing.expectEqual(@as(u32, 1), io.read_calls);
    try testing.expectEqual(@as(u32, 1), io.write_calls);
    try testing.expectEqual(@as(u32, 0), io.write_used);
    try testing.expectEqual(std.math.maxInt(u32), out_len);
}

test "rabook_compile: external pool offsets and mode" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    var ctx: rc.fw_rabook_ctx_t = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));
    const href = rc.fw_rabook_intern(&ctx, "spooled.bin");
    var off: u32 = std.math.maxInt(u32);
    try testing.expectEqual(@as(u32, 0), rc.fw_rabook_add_image_external(
        &ctx,
        href,
        2,
        2,
        @intCast(fw_book.k_book_image_gray4),
        @intCast(fw_book.k_book_pixfmt_gray4),
        2,
        &off,
    ));
    try testing.expectEqual(@as(u32, 0), off);
    try testing.expectEqual(@as(u32, 1), rc.fw_rabook_add_image_external(
        &ctx,
        href,
        2,
        3,
        @intCast(fw_book.k_book_image_gray4),
        @intCast(fw_book.k_book_pixfmt_gray4),
        3,
        &off,
    ));
    try testing.expectEqual(@as(u32, 2), off);
    try testing.expectEqual(@as(u32, 5), ctx.image_pool_size);

    const local: [1]u8 = @splat(0);
    try testing.expectEqual(fw_book.k_book_nil, rc.fw_rabook_add_image(
        &ctx,
        href,
        1,
        1,
        @intCast(fw_book.k_book_image_gray4),
        @intCast(fw_book.k_book_pixfmt_gray4),
        &local,
        1,
    ));
    try testing.expect(ctx.failed);
}

test "rabook_compile: external pool uint32 overflow" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    var ctx: rc.fw_rabook_ctx_t = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));
    const href = rc.fw_rabook_intern(&ctx, "spooled.bin");
    var off: u32 = 0;
    ctx.image_pool_size = std.math.maxInt(u32);
    try testing.expectEqual(fw_book.k_book_nil, rc.fw_rabook_add_image_external(
        &ctx,
        href,
        1,
        1,
        @intCast(fw_book.k_book_image_gray4),
        @intCast(fw_book.k_book_pixfmt_gray4),
        1,
        &off,
    ));
    try testing.expect(ctx.failed);
    try testing.expectEqual(std.math.maxInt(u32), ctx.image_pool_size);
}

test "rabook_compile: external pool layout overflow" {
    _ = fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    var ctx: rc.fw_rabook_ctx_t = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));
    const href = rc.fw_rabook_intern(&ctx, "spooled.bin");
    var off: u32 = 0;
    try testing.expectEqual(@as(u32, 0), rc.fw_rabook_add_image_external(
        &ctx,
        href,
        1,
        1,
        @intCast(fw_book.k_book_image_gray4),
        @intCast(fw_book.k_book_pixfmt_gray4),
        std.math.maxInt(u32),
        &off,
    ));
    var io: RabookStreamIo = .{
        .read_data = &s_fixture.external_pool,
        .write_data = &s_fixture.stream_out,
        .read_len = @intCast(@sizeOf(@TypeOf(s_fixture.external_pool))),
        .write_cap = @intCast(@sizeOf(@TypeOf(s_fixture.stream_out))),
    };
    var scratch: [1]u8 = @splat(0);
    var out_len: u32 = std.math.maxInt(u32);
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rc.fw_rabook_finalize_stream(
        &ctx,
        internalStreamRead,
        &io,
        internalStreamWrite,
        &io,
        &scratch,
        @intCast(scratch.len),
        &out_len,
    ));
    try testing.expectEqual(@as(u32, 0), io.read_calls);
    try testing.expectEqual(@as(u32, 0), io.write_calls);
    try testing.expectEqual(std.math.maxInt(u32), out_len);
}
