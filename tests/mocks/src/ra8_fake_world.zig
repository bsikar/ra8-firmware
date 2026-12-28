// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-side TrustZone partition mock.

const err = @import("fw_core").err;

pub const Err = err.Err;
pub const max_regions: usize = 16;
pub const ra8_fake_world_max_regions: u8 = max_regions;

pub const WorldAttr = u8;
pub const Ra8FakeWorldAttr = WorldAttr;
pub const attr_secure: WorldAttr = 0;
pub const attr_ns: WorldAttr = 1;
pub const ra8_fake_world_attr_secure: WorldAttr = attr_secure;
pub const ra8_fake_world_attr_ns: WorldAttr = attr_ns;

const Region = struct {
    start: usize = 0,
    end: usize = 0,
    attr: WorldAttr = attr_secure,
    in_use: bool = false,
};

var s_regions: [max_regions]Region = @splat(.{});

pub fn reset() void {
    for (&s_regions) |*r| {
        r.* = .{};
    }
}

fn internalMark(ptr: ?*const anyopaque, len: u32, attr: WorldAttr) Err {
    if (len == 0) {
        return err.invalid_arg;
    }
    const base = if (ptr) |p| @intFromPtr(p) else 0;
    for (&s_regions) |*r| {
        if (!r.in_use) {
            r.start = base;
            r.end = base +% @as(usize, len);
            r.attr = attr;
            r.in_use = true;
            return err.ok;
        }
    }
    return err.no_mem;
}

pub fn markNs(ptr: ?*const anyopaque, len: u32) Err {
    return internalMark(ptr, len, attr_ns);
}

pub fn markS(ptr: ?*const anyopaque, len: u32) Err {
    return internalMark(ptr, len, attr_secure);
}

pub fn checkNsRange(ptr: ?*const anyopaque, len: u32) bool {
    if (len == 0) {
        return false;
    }
    const want_start = if (ptr) |p| @intFromPtr(p) else 0;
    const want_end = want_start +% @as(usize, len);

    var ns_covered = false;
    for (&s_regions) |*r| {
        if (!r.in_use) continue;
        const overlaps = (r.start < want_end) and (r.end > want_start);
        if (overlaps and (r.attr == attr_secure)) {
            return false;
        }
        if ((r.attr == attr_ns) and (r.start <= want_start) and (r.end >= want_end)) {
            ns_covered = true;
        }
    }
    return ns_covered;
}

pub const ra8_fake_world_reset = reset;
pub const ra8_fake_world_mark_ns = markNs;
pub const ra8_fake_world_mark_s = markS;
pub const ra8_fake_world_check_ns_range = checkNsRange;
