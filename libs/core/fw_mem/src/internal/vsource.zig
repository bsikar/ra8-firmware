//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The object-source registry (Layer 1): the map from an `object_id` to
//! the backing that holds its bytes, and the loader the Layer-2 page cache
//! calls on a miss.
//!
//! Two kinds of backing share one registry. A **paged** object reads through a
//! callback the app binds to a block device or a file, so this layer names no
//! storage dependency at all. An **XIP** object is already memory-mapped, so it
//! is handed back as a pointer with no copy and no cache frame.
//!
//! The C spelled the distinction as `xip != NULL` and re-tested it at each use.
//! Here it is resolved once into `Backing`, so a paged object with no callback
//! is an error code rather than a call through a null pointer, and a frame
//! arrives as a slice of its real length, so every copy is bounds-checked
//! rather than trusting `&o->xip[offset]`.
//!
//! Zero allocation (NASA P10 Rule 3): the caller owns the object array.

const std = @import("std");

const vocab = @import("vocab.zig");

const Err = vocab.Err;
/// `ra8_vsource_read_fn`: read `len` bytes at `offset` from a paged object's
/// backing. Stored in the object, so it costs the archive no extern.
pub const ReadFn = *const fn (
    ctx: ?*anyopaque,
    offset: u64,
    buf: [*]u8,
    len: u32,
) callconv(.c) u16;

/// `ra8_vsource_obj_t`, field for field. The caller allocates the array, so
/// the layout is C's.
pub const Obj = extern struct {
    read: ?ReadFn = null,
    ctx: ?*anyopaque = null,
    xip: ?[*]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

/// `ra8_vsource_t`, field for field, with `count <= cap` as its invariant.
pub const Registry = extern struct {
    objs: ?[*]Obj = null,
    cap: u32 = 0,
    count: u32 = 0,
};

/// What an object's bytes actually come from, resolved from `Obj` once.
const Backing = union(enum) {
    xip: [*]const u8,
    paged: struct { read: ReadFn, ctx: ?*anyopaque, base: u64 },
};

fn backingOf(obj: *const Obj) ?Backing {
    if (obj.xip) |base| return .{ .xip = base };
    const read = obj.read orelse return null;
    return .{ .paged = .{ .read = read, .ctx = obj.ctx, .base = obj.base } };
}

/// Bind an empty registry over a caller-owned object array.
pub fn init(self: *Registry, objs: []Obj) Err {
    if (objs.len == 0) return .invalid_size;
    const cap_u32 = std.math.cast(u32, objs.len) orelse return .invalid_size;
    self.* = .{ .objs = objs.ptr, .cap = cap_u32, .count = 0 };
    return .ok;
}

/// The registered objects, as a slice. Empty until `init` binds the array.
fn slots(self: *const Registry) []Obj {
    const objs = self.objs orelse return &.{};
    return objs[0..@min(self.count, self.cap)];
}

fn object(self: *const Registry, object_id: u32) ?*const Obj {
    const registered = slots(self);
    if (object_id >= registered.len) return null;
    return &registered[object_id];
}

fn append(self: *Registry, obj: Obj, out_id: *u32) Err {
    const objs = self.objs orelse return .invalid_state;
    if (obj.size == 0) return .invalid_size;
    if (self.count >= self.cap) return .no_mem;
    objs[self.count] = obj;
    out_id.* = self.count;
    self.count += 1;
    return .ok;
}

/// Register a storage-paged object; `out_id` receives its `object_id`.
pub fn addPaged(
    self: *Registry,
    read: ReadFn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: *u32,
) Err {
    return append(self, .{ .read = read, .ctx = ctx, .base = base, .size = size }, out_id);
}

/// Register a memory-mapped object; `out_id` receives its `object_id`.
pub fn addXip(self: *Registry, xip: [*]const u8, size: u64, out_id: *u32) Err {
    return append(self, .{ .xip = xip, .size = size }, out_id);
}

/// Fill a page frame from an object: the `fw_vmem_loader_fn` adapter. The
/// whole frame is zeroed first, so a short tail at the object's end reads back
/// as zeros.
pub fn load(self: *const Registry, object_id: u32, offset: u64, frame: []u8) Err {
    const obj = object(self, object_id) orelse return .out_of_range;
    if (offset >= obj.size) return .out_of_range;

    const wanted = @min(obj.size - offset, @as(u64, frame.len));
    const to_fill = std.math.cast(usize, wanted) orelse return .out_of_range;
    @memset(frame, 0);

    switch (backingOf(obj) orelse return .invalid_state) {
        .xip => |base| {
            const start = std.math.cast(usize, offset) orelse return .out_of_range;
            _ = std.math.add(usize, start, to_fill) catch return .out_of_range;
            @memcpy(frame[0..to_fill], base[start..][0..to_fill]);
            return .ok;
        },
        .paged => |p| {
            const abs_off = std.math.add(u64, p.base, offset) catch return .out_of_range;
            const read_len = std.math.cast(u32, to_fill) orelse return .invalid_size;
            return Err.from(p.read(p.ctx, abs_off, frame.ptr, read_len));
        },
    }
}

/// A direct pointer into an XIP object: no copy, no cache frame.
pub fn xipPtr(self: *const Registry, object_id: u32, offset: u64, len: u32) union(enum) {
    ptr: [*]const u8,
    failed: Err,
} {
    const obj = object(self, object_id) orelse return .{ .failed = .out_of_range };
    const base = obj.xip orelse return .{ .failed = .not_supported };
    if (offset >= obj.size) return .{ .failed = .out_of_range };
    if (len > obj.size - offset) return .{ .failed = .out_of_range };
    const start = std.math.cast(usize, offset) orelse return .{ .failed = .out_of_range };
    return .{ .ptr = base + start };
}

comptime {
    // The caller allocates both of these (a `static` in the shelf example, a
    // stack local in the suites), so their widths are C's, not Zig's choice.
    // Spelled out per pointer width rather than derived from the struct under
    // test, which would assert nothing.
    const ptr_bytes = @sizeOf(usize);
    std.debug.assert(@offsetOf(Obj, "read") == 0);
    std.debug.assert(@offsetOf(Obj, "ctx") == ptr_bytes);
    std.debug.assert(@offsetOf(Obj, "xip") == 2 * ptr_bytes);
    std.debug.assert(@offsetOf(Obj, "base") == if (ptr_bytes == 8) 24 else 16);
    std.debug.assert(@offsetOf(Obj, "size") == if (ptr_bytes == 8) 32 else 24);
    std.debug.assert(@sizeOf(Obj) == if (ptr_bytes == 8) 40 else 32);

    std.debug.assert(@offsetOf(Registry, "objs") == 0);
    std.debug.assert(@offsetOf(Registry, "cap") == ptr_bytes);
    std.debug.assert(@offsetOf(Registry, "count") == ptr_bytes + 4);
    std.debug.assert(@sizeOf(Registry) == if (ptr_bytes == 8) 16 else 12);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const vsource = @import("vsource.zig");

    const store_bytes = 256;

    /// A paged backing that fills each byte with `offset & 0xFF`, so a caller can
    /// tell exactly which absolute offset every byte came from.
    const Store = struct {
        var reads: u32 = 0;
        var fail_with: u16 = 0;

        fn read(_: ?*anyopaque, offset: u64, buf: [*]u8, len: u32) callconv(.c) u16 {
            reads += 1;
            if (fail_with != 0) return fail_with;
            if (offset + len > store_bytes) return Err.out_of_range.code();
            for (buf[0..len], 0..) |*b, i| b.* = @truncate(offset + i);
            return Err.ok.code();
        }

        fn reset() void {
            reads = 0;
            fail_with = 0;
        }
    };

    fn xipBytes() [store_bytes]u8 {
        var bytes: [store_bytes]u8 = undefined;
        for (&bytes, 0..) |*b, i| b.* = @truncate(i);
        return bytes;
    }

    test "init rejects an empty array and leaves the registry unbound" {
        var vs: vsource.Registry = .{};
        try std.testing.expectEqual(Err.invalid_size, vsource.init(&vs, &.{}));
        try std.testing.expectEqual(@as(?[*]vsource.Obj, null), vs.objs);
        try std.testing.expectEqual(@as(u32, 0), vs.count);
    }

    test "ids are handed out in registration order" {
        var objs: [3]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        try std.testing.expectEqual(Err.ok, vsource.init(&vs, &objs));

        var first: u32 = 0xFFFF;
        var second: u32 = 0xFFFF;
        try std.testing.expectEqual(Err.ok, vsource.addPaged(&vs, Store.read, null, 0, 100, &first));
        const xip = xipBytes();
        try std.testing.expectEqual(Err.ok, vsource.addXip(&vs, &xip, store_bytes, &second));
        try std.testing.expectEqual(@as(u32, 0), first);
        try std.testing.expectEqual(@as(u32, 1), second);
        try std.testing.expectEqual(@as(u32, 2), vs.count);
    }

    test "a zero-size object is refused and the registry is unchanged" {
        var objs: [2]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);

        var id: u32 = 0;
        try std.testing.expectEqual(Err.invalid_size, vsource.addPaged(&vs, Store.read, null, 0, 0, &id));
        const xip = xipBytes();
        try std.testing.expectEqual(Err.invalid_size, vsource.addXip(&vs, &xip, 0, &id));
        try std.testing.expectEqual(@as(u32, 0), vs.count);
    }

    test "a full registry reports no_mem" {
        var objs: [1]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);

        var id: u32 = 0;
        try std.testing.expectEqual(Err.ok, vsource.addPaged(&vs, Store.read, null, 0, 8, &id));
        try std.testing.expectEqual(Err.no_mem, vsource.addPaged(&vs, Store.read, null, 0, 8, &id));
        try std.testing.expectEqual(@as(u32, 1), vs.count);
    }

    test "an unbound registry answers out_of_range rather than dereferencing" {
        const vs: vsource.Registry = .{};
        var frame: [16]u8 = undefined;
        try std.testing.expectEqual(Err.out_of_range, vsource.load(&vs, 0, 0, &frame));
        try std.testing.expectEqual(Err.out_of_range, vsource.xipPtr(&vs, 0, 0, 4).failed);
    }

    test "an unknown id is out_of_range, not a read of slot zero" {
        var objs: [2]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        var id: u32 = 0;
        _ = vsource.addPaged(&vs, Store.read, null, 0, 100, &id);
        Store.reset();

        var frame: [16]u8 = undefined;
        try std.testing.expectEqual(Err.out_of_range, vsource.load(&vs, 9, 0, &frame));
        try std.testing.expectEqual(@as(u32, 0), Store.reads);
    }

    test "a paged frame carries the object's absolute offsets" {
        var objs: [1]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        var id: u32 = 0;
        _ = vsource.addPaged(&vs, Store.read, null, 32, 100, &id);
        Store.reset();

        var frame: [16]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vsource.load(&vs, id, 64, &frame));
        // base 32 + offset 64 == 96, so the frame opens at 96.
        try std.testing.expectEqual(@as(u8, 96), frame[0]);
        try std.testing.expectEqual(@as(u8, 96 + 15), frame[15]);
        try std.testing.expectEqual(@as(u32, 1), Store.reads);
    }

    test "the tail past the object end reads back as zeros" {
        var objs: [1]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        var id: u32 = 0;
        _ = vsource.addPaged(&vs, Store.read, null, 0, 100, &id);
        Store.reset();

        var frame: [64]u8 = undefined;
        @memset(&frame, 0xAA);
        // 36 bytes of object left at offset 64, so the last 28 are padding.
        try std.testing.expectEqual(Err.ok, vsource.load(&vs, id, 64, &frame));
        try std.testing.expectEqual(@as(u8, 64), frame[0]);
        try std.testing.expectEqual(@as(u8, 99), frame[35]);
        for (frame[36..]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    test "offset at or past the object end is out_of_range" {
        var objs: [1]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        var id: u32 = 0;
        _ = vsource.addPaged(&vs, Store.read, null, 0, 100, &id);

        var frame: [16]u8 = undefined;
        try std.testing.expectEqual(Err.out_of_range, vsource.load(&vs, id, 100, &frame));
        try std.testing.expectEqual(Err.out_of_range, vsource.load(&vs, id, 1000, &frame));
    }

    test "the backing's own error code reaches the caller unflattened" {
        var objs: [1]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        var id: u32 = 0;
        _ = vsource.addPaged(&vs, Store.read, null, 0, 100, &id);
        Store.reset();
        Store.fail_with = 0x311;

        var frame: [16]u8 = undefined;
        try std.testing.expectEqual(Err.from(0x311), vsource.load(&vs, id, 0, &frame));
        Store.reset();
    }

    test "an xip frame is a copy of the mapped bytes, no callback involved" {
        var objs: [1]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        const xip = xipBytes();
        var id: u32 = 0;
        _ = vsource.addXip(&vs, &xip, store_bytes, &id);
        Store.reset();

        var frame: [16]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vsource.load(&vs, id, 32, &frame));
        try std.testing.expectEqualSlices(u8, xip[32..48], &frame);
        try std.testing.expectEqual(@as(u32, 0), Store.reads);
    }

    test "xipPtr hands back the mapped address itself" {
        var objs: [1]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        const xip = xipBytes();
        var id: u32 = 0;
        _ = vsource.addXip(&vs, &xip, store_bytes, &id);

        const got = vsource.xipPtr(&vs, id, 32, 16);
        try std.testing.expectEqual(@as([*]const u8, @ptrCast(&xip[32])), got.ptr);
    }

    test "xipPtr refuses a paged object and a span past the end" {
        var objs: [2]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        var paged: u32 = 0;
        var mapped: u32 = 0;
        _ = vsource.addPaged(&vs, Store.read, null, 0, 100, &paged);
        const xip = xipBytes();
        _ = vsource.addXip(&vs, &xip, store_bytes, &mapped);

        try std.testing.expectEqual(Err.not_supported, vsource.xipPtr(&vs, paged, 0, 4).failed);
        try std.testing.expectEqual(Err.out_of_range, vsource.xipPtr(&vs, mapped, 250, 16).failed);
        try std.testing.expectEqual(Err.out_of_range, vsource.xipPtr(&vs, mapped, store_bytes, 0).failed);
        // The last byte of the object is still in range.
        var last: [1]u8 = .{0};
        try std.testing.expectEqual(Err.ok, vsource.load(&vs, mapped, store_bytes - 1, &last));
        try std.testing.expectEqual(@as(u8, store_bytes - 1), last[0]);
    }

    test "an object with neither backing is an error, not a null call" {
        // A forged registry: the C would have called through a null read pointer.
        var objs = [_]vsource.Obj{.{ .size = 64 }};
        const vs: vsource.Registry = .{ .objs = &objs, .cap = 1, .count = 1 };

        var frame: [16]u8 = undefined;
        try std.testing.expectEqual(Err.invalid_state, vsource.load(&vs, 0, 0, &frame));
    }

    test "paged base+offset overflow returns out_of_range instead of trapping" {
        var objs: [1]vsource.Obj = undefined;
        var vs: vsource.Registry = .{};
        _ = vsource.init(&vs, &objs);
        var id: u32 = 0;
        try std.testing.expectEqual(
            Err.ok,
            vsource.addPaged(&vs, Store.read, null, std.math.maxInt(u64) - 4, 32, &id),
        );
        Store.reset();
        var frame: [8]u8 = @splat(0xCC);
        try std.testing.expectEqual(Err.out_of_range, vsource.load(&vs, id, 8, &frame));
        try std.testing.expectEqual(@as(u32, 0), Store.reads);
    }
};
