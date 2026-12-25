//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The byte-stream adapter over a page-cached object. A read of an
//! arbitrary `(offset, len)` span walks the covering cache frames one at a
//! time: page the frame holding the cursor in, copy the in-frame slice, release
//! the pin, advance. At most one frame is pinned at any instant, so the
//! resident set is the caller's fixed pool plus O(1), never the object size.
//!
//! The reason this file exists rather than the caller just calling the cache is
//! the short-read distinction. A span can come back short for two
//! unrelated reasons, and a consumer that confuses them compiles a truncated
//! book off a dying card and calls it a success. So a read returns a `Read`,
//! carrying the byte count AND the verdict together, and there is no way to
//! take one without seeing the other.
//!
//! The cache is injected at comptime: `mem.zig` supplies the real page
//! cache, the tests supply a fake. The calls stay direct, and this file holds
//! no `extern`, so it can be a host test root.

const std = @import("std");

const vmem = @import("vmem.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;
/// The page cache this adapter streams over. One mirror of `fw_vmem_t` and
/// `fw_vmem_cfg_t` exists, in `vmem.zig`, and this is it: a second copy here
/// would be free to drift from the header the first one tracks. Only
/// `cfg.frame_bytes` is read, at bind time.
const Cfg = vmem.Cfg;
const Vmem = vmem.State;
/// `fw_vmem_stream_t`, field for field.
pub const Stream = extern struct {
    vm: ?*Vmem = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u64 = 0,
};

/// A frame the cache handed back, or the reason it would not.
pub const Frame = union(enum) {
    page: []const u8,
    failed: Err,
};

/// What a read produced: the bytes genuinely copied, and the verdict. `.ok`
/// with `copied < requested` is end of file; anything else is a failed frame
/// with `copied` holding what was good before it.
pub const Read = struct {
    copied: u32 = 0,
    err: Err = .ok,
};

comptime {
    std.debug.assert(@offsetOf(Stream, "object_id") == @sizeOf(usize));
    std.debug.assert(@offsetOf(Stream, "frame_bytes") == @sizeOf(usize) + 4);
    // `size` is 8-aligned on both widths, which lands it at 16 either way.
    std.debug.assert(@offsetOf(Stream, "size") == 16);
    std.debug.assert(@offsetOf(Cfg, "frame_bytes") == @sizeOf(usize));
}

pub fn init(stream: *Stream, vm: *Vmem, object_id: u32, size: u64) Err {
    if (size == 0) return .invalid_size;
    const frame_bytes = vm.cfg.frame_bytes;
    if (frame_bytes == 0) return .invalid_size;

    stream.* = .{
        .vm = vm,
        .object_id = object_id,
        .frame_bytes = frame_bytes,
        .size = size,
    };
    return .ok;
}

/// One frame-sized step of the walk.
const Step = struct {
    frame_base: u64,
    in_frame: u32,
    chunk: u32,
};

fn step(cur: u64, remaining: u32, frame_bytes: u32) Step {
    const frame_base = cur - (cur % @as(u64, frame_bytes));
    const in_frame: u32 = @intCast(cur - frame_base);
    return .{
        .frame_base = frame_base,
        .in_frame = in_frame,
        .chunk = @min(remaining, frame_bytes - in_frame),
    };
}

/// Bytes the object can actually serve from `offset`, clamped to `len`.
fn wanted(stream: *const Stream, offset: u64, len: u32) u32 {
    const avail = stream.size - offset;
    return if (len > avail) @intCast(avail) else len;
}

pub fn readChecked(comptime Cache: type, stream: *const Stream, offset: u64, buf: []u8) Read {
    if (stream.frame_bytes == 0) return .{ .err = .invalid_state };
    if (buf.len == 0) return .{ .err = .invalid_size };
    if (offset >= stream.size) return .{}; // Clean end of file.

    const req_len: u32 = @intCast(@min(buf.len, @as(usize, std.math.maxInt(u32))));
    const want = wanted(stream, offset, req_len);
    var done: u32 = 0;
    var cur = offset;

    // Bounded: every pass copies at least one byte and `done` rises toward the
    // fixed `want`, so the walk runs at most `want` times.
    while (done < want) {
        const at = step(cur, want - done, stream.frame_bytes);
        const frame = switch (Cache.get(stream.vm, stream.object_id, at.frame_base, stream.frame_bytes)) {
            .failed => |err| return .{ .copied = done, .err = err },
            .page => |page| page,
        };
        if (at.in_frame > frame.len or at.chunk > frame.len - at.in_frame) {
            _ = Cache.put(stream.vm, frame);
            return .{ .copied = done, .err = .invalid_size };
        }
        @memcpy(buf[done..][0..at.chunk], frame[at.in_frame..][0..at.chunk]);

        const released = Cache.put(stream.vm, frame);
        if (released != .ok) return .{ .copied = done, .err = released };

        done += at.chunk;
        cur += at.chunk;
    }

    return .{ .copied = done };
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    // SPDX-License-Identifier: MIT
    // Copyright (c) 2026 Brighton Sikarskie
    //
    // The stream adapter against a fake page cache. The fake is the point: it can
    // fail a chosen frame, which is the case the real cache will not reproduce on
    // demand and the case the vmem error fix was about.

    const vmem_stream = @import("vmem_stream.zig");

    const frame_bytes: u32 = 16;
    const object_bytes: u64 = 100;
    const object_id: u32 = 7;

    /// Backing bytes: byte i is `i` mod 251, so any window has a checkable value.
    var backing: [object_bytes]u8 = undefined;

    /// Scratch the fake hands out as the pinned frame.
    var frame: [frame_bytes]u8 = undefined;

    /// Frame base that `get` refuses, or null to serve everything.
    var fail_at: ?u64 = null;
    /// Error `get` raises at `fail_at`.
    var fail_with: Err = .invalid_state;
    /// Error `put` raises, once, on the next release.
    var put_fails_with: ?Err = null;
    /// Frames currently pinned; the adapter promises at most one.
    var pinned: i32 = 0;
    var max_pinned: i32 = 0;

    fn reset() void {
        for (&backing, 0..) |*byte, i| byte.* = @intCast(i % 251);
        fail_at = null;
        fail_with = .invalid_state;
        put_fails_with = null;
        pinned = 0;
        max_pinned = 0;
    }

    const FakeCache = struct {
        pub fn get(_: ?*Vmem, id: u32, offset: u64, bytes: u32) vmem_stream.Frame {
            std.debug.assert(id == object_id);
            std.debug.assert(bytes == frame_bytes);
            std.debug.assert(offset % frame_bytes == 0);
            if (fail_at) |bad| {
                if (offset == bad) return .{ .failed = fail_with };
            }
            const end = @min(offset + frame_bytes, object_bytes);
            const span = backing[@intCast(offset)..@intCast(end)];
            @memset(&frame, 0);
            @memcpy(frame[0..span.len], span);
            pinned += 1;
            max_pinned = @max(max_pinned, pinned);
            return .{ .page = &frame };
        }

        pub fn put(_: ?*Vmem, _: []const u8) Err {
            pinned -= 1;
            if (put_fails_with) |err| {
                put_fails_with = null;
                return err;
            }
            return .ok;
        }
    };

    fn bound() Stream {
        return .{
            .vm = null,
            .object_id = object_id,
            .frame_bytes = frame_bytes,
            .size = object_bytes,
        };
    }

    fn read(stream: *const Stream, offset: u64, buf: []u8) vmem_stream.Read {
        return vmem_stream.readChecked(FakeCache, stream, offset, buf);
    }

    test "init binds from the cache config" {
        var cfg = std.mem.zeroes(Cfg);
        cfg.frame_bytes = frame_bytes;
        var vm = Vmem{ .cfg = cfg };

        var stream = Stream{};
        try std.testing.expectEqual(Err.ok, vmem_stream.init(&stream, &vm, object_id, object_bytes));
        try std.testing.expectEqual(@as(u32, frame_bytes), stream.frame_bytes);
        try std.testing.expectEqual(object_bytes, stream.size);
        try std.testing.expectEqual(object_id, stream.object_id);
        try std.testing.expectEqual(@as(?*Vmem, &vm), stream.vm);
    }

    test "init rejects a zero size and a zero frame" {
        var cfg = std.mem.zeroes(Cfg);
        cfg.frame_bytes = frame_bytes;
        var vm = Vmem{ .cfg = cfg };

        var stream = Stream{};
        try std.testing.expectEqual(Err.invalid_size, vmem_stream.init(&stream, &vm, object_id, 0));
        try std.testing.expectEqual(@as(u32, 0), stream.frame_bytes);

        var zero = Vmem{ .cfg = std.mem.zeroes(Cfg) };
        try std.testing.expectEqual(
            Err.invalid_size,
            vmem_stream.init(&stream, &zero, object_id, object_bytes),
        );
        try std.testing.expectEqual(@as(u32, 0), stream.frame_bytes);
    }

    test "an unbound stream is rejected before anything is read" {
        reset();
        const stream = Stream{};
        var buf: [4]u8 = undefined;
        const got = read(&stream, 0, &buf);
        try std.testing.expectEqual(Err.invalid_state, got.err);
        try std.testing.expectEqual(@as(u32, 0), got.copied);
    }

    test "a zero-length request is rejected, and is checked after binding" {
        reset();
        const stream = bound();
        var buf: [0]u8 = undefined;
        const got = read(&stream, 0, &buf);
        try std.testing.expectEqual(Err.invalid_size, got.err);
        try std.testing.expectEqual(@as(u32, 0), got.copied);
    }

    test "a window inside one frame copies the object's bytes" {
        reset();
        const stream = bound();
        var buf: [8]u8 = undefined;
        const got = read(&stream, 4, &buf);
        try std.testing.expectEqual(Err.ok, got.err);
        try std.testing.expectEqual(@as(u32, 8), got.copied);
        try std.testing.expectEqualSlices(u8, backing[4..12], &buf);
    }

    test "a window spanning frames is stitched in order" {
        reset();
        const stream = bound();
        var buf: [40]u8 = undefined;
        const got = read(&stream, 10, &buf);
        try std.testing.expectEqual(Err.ok, got.err);
        try std.testing.expectEqual(@as(u32, 40), got.copied);
        try std.testing.expectEqualSlices(u8, backing[10..50], &buf);
    }

    test "a frame-aligned whole-object read walks every frame" {
        reset();
        const stream = bound();
        var buf: [object_bytes]u8 = undefined;
        const got = read(&stream, 0, &buf);
        try std.testing.expectEqual(Err.ok, got.err);
        try std.testing.expectEqual(@as(u32, object_bytes), got.copied);
        try std.testing.expectEqualSlices(u8, &backing, &buf);
    }

    test "only one frame is pinned at a time" {
        reset();
        const stream = bound();
        var buf: [object_bytes]u8 = undefined;
        _ = read(&stream, 0, &buf);
        try std.testing.expectEqual(@as(i32, 1), max_pinned);
        try std.testing.expectEqual(@as(i32, 0), pinned);
    }

    test "a read running past the end is a short ok, not an error" {
        reset();
        const stream = bound();
        var buf: [32]u8 = undefined;
        const got = read(&stream, object_bytes - 10, &buf);
        try std.testing.expectEqual(Err.ok, got.err);
        try std.testing.expectEqual(@as(u32, 10), got.copied);
        try std.testing.expectEqualSlices(u8, backing[object_bytes - 10 ..], buf[0..10]);
    }

    test "a read starting at or past the end copies nothing and does not fail" {
        reset();
        const stream = bound();
        var buf: [8]u8 = undefined;

        const at_end = read(&stream, object_bytes, &buf);
        try std.testing.expectEqual(Err.ok, at_end.err);
        try std.testing.expectEqual(@as(u32, 0), at_end.copied);

        const past = read(&stream, object_bytes + 4096, &buf);
        try std.testing.expectEqual(Err.ok, past.err);
        try std.testing.expectEqual(@as(u32, 0), past.copied);

        try std.testing.expectEqual(@as(i32, 0), max_pinned);
    }

    // The case: a failing frame must not read as a clean end of file.
    test "a failed frame reports the cache's error with the bytes copied so far" {
        reset();
        fail_at = 32;
        fail_with = .invalid_state;
        const stream = bound();

        var buf: [48]u8 = undefined;
        const got = read(&stream, 0, &buf);
        try std.testing.expectEqual(Err.invalid_state, got.err);
        try std.testing.expectEqual(@as(u32, 32), got.copied);
        try std.testing.expectEqualSlices(u8, backing[0..32], buf[0..32]);
        try std.testing.expectEqual(@as(i32, 0), pinned);
    }

    test "a failure on the very first frame copies nothing but still is not ok" {
        reset();
        fail_at = 0;
        const stream = bound();

        var buf: [8]u8 = undefined;
        const got = read(&stream, 0, &buf);
        try std.testing.expectEqual(Err.invalid_state, got.err);
        try std.testing.expectEqual(@as(u32, 0), got.copied);
    }

    test "the cache's own error code passes through unflattened" {
        reset();
        fail_at = 0;
        fail_with = Err.from(0x311);
        const stream = bound();

        var buf: [8]u8 = undefined;
        const got = read(&stream, 0, &buf);
        try std.testing.expectEqual(@as(u16, 0x311), got.err.code());
    }

    test "a failed release is reported, and the bytes before it are not claimed" {
        reset();
        put_fails_with = .invalid_arg;
        const stream = bound();

        var buf: [24]u8 = undefined;
        const got = read(&stream, 0, &buf);
        try std.testing.expectEqual(Err.invalid_arg, got.err);
        try std.testing.expectEqual(@as(u32, 0), got.copied);
    }

    test "a one-byte read at every offset returns that byte" {
        reset();
        const stream = bound();
        var offset: u64 = 0;
        while (offset < object_bytes) : (offset += 1) {
            var buf: [1]u8 = undefined;
            const got = read(&stream, offset, &buf);
            try std.testing.expectEqual(Err.ok, got.err);
            try std.testing.expectEqual(@as(u32, 1), got.copied);
            try std.testing.expectEqual(backing[@intCast(offset)], buf[0]);
        }
    }

    test "every window of every length reads the object's bytes" {
        reset();
        const stream = bound();
        var buf: [object_bytes]u8 = undefined;
        var offset: u64 = 0;
        while (offset < object_bytes) : (offset += 1) {
            var len: u32 = 1;
            while (len <= object_bytes) : (len += 7) {
                const got = read(&stream, offset, buf[0..len]);
                try std.testing.expectEqual(Err.ok, got.err);
                const expect = @min(@as(u64, len), object_bytes - offset);
                try std.testing.expectEqual(@as(u32, @intCast(expect)), got.copied);
                try std.testing.expectEqualSlices(
                    u8,
                    backing[@intCast(offset)..@intCast(offset + expect)],
                    buf[0..got.copied],
                );
            }
        }
    }

    test "a size that is not a whole number of frames still serves its last partial frame" {
        reset();
        var stream = bound();
        stream.size = 20; // one full frame plus four bytes
        var buf: [32]u8 = undefined;
        const got = read(&stream, 0, &buf);
        try std.testing.expectEqual(Err.ok, got.err);
        try std.testing.expectEqual(@as(u32, 20), got.copied);
        try std.testing.expectEqualSlices(u8, backing[0..20], buf[0..20]);
    }

    test "a short frame returned by the cache is rejected and still released" {
        const ShortCache = struct {
            var releases: u32 = 0;
            var short_page: [4]u8 = .{ 1, 2, 3, 4 };
            pub fn get(_: ?*Vmem, _: u32, _: u64, _: u32) vmem_stream.Frame {
                return .{ .page = &short_page };
            }
            pub fn put(_: ?*Vmem, _: []const u8) Err {
                releases += 1;
                return .ok;
            }
        };
        ShortCache.releases = 0;
        const stream = bound();
        var buf: [16]u8 = undefined;
        const got = vmem_stream.readChecked(ShortCache, &stream, 0, &buf);
        try std.testing.expectEqual(Err.invalid_size, got.err);
        try std.testing.expectEqual(@as(u32, 0), got.copied);
        try std.testing.expectEqual(@as(u32, 1), ShortCache.releases);
    }
};
