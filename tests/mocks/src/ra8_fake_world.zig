// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-side TrustZone partition mock.

const c = @import("mocks_src_compat");

const Region = struct {
    start: usize = 0,
    end: usize = 0,
    attr: c.ra8_fake_world_attr_t = c.k_ra8_fake_world_attr_secure,
    in_use: bool = false,
};

var s_regions: [c.k_ra8_fake_world_max_regions]Region = @splat(.{});

export fn ra8_fake_world_reset() callconv(.c) void {
    for (&s_regions) |*r| {
        r.* = .{};
    }
}

fn internalMark(ptr: ?*const anyopaque, len: u32, attr: c.ra8_fake_world_attr_t) c.ra8_err_t {
    if (len == 0) {
        return c.k_ra8_err_invalid_arg;
    }
    const base = if (ptr) |p| @intFromPtr(p) else 0;
    for (&s_regions) |*r| {
        if (!r.in_use) {
            r.start = base;
            r.end = base +% @as(usize, len);
            r.attr = attr;
            r.in_use = true;
            return c.k_ra8_ok;
        }
    }
    return c.k_ra8_err_no_mem;
}

export fn ra8_fake_world_mark_ns(ptr: ?*const anyopaque, len: u32) callconv(.c) c.ra8_err_t {
    return internalMark(ptr, len, c.k_ra8_fake_world_attr_ns);
}

export fn ra8_fake_world_mark_s(ptr: ?*const anyopaque, len: u32) callconv(.c) c.ra8_err_t {
    return internalMark(ptr, len, c.k_ra8_fake_world_attr_secure);
}

export fn ra8_fake_world_check_ns_range(ptr: ?*const anyopaque, len: u32) callconv(.c) bool {
    if (len == 0) {
        return false;
    }
    const want_start = if (ptr) |p| @intFromPtr(p) else 0;
    const want_end = want_start +% @as(usize, len);

    var ns_covered = false;
    for (&s_regions) |*r| {
        if (!r.in_use) continue;
        const overlaps = (r.start < want_end) and (r.end > want_start);
        if (overlaps and (r.attr == c.k_ra8_fake_world_attr_secure)) {
            return false;
        }
        if ((r.attr == c.k_ra8_fake_world_attr_ns) and (r.start <= want_start) and (r.end >= want_end)) {
            ns_covered = true;
        }
    }
    return ns_covered;
}
