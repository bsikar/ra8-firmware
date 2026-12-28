// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Bounded exFAT directory-listing assertions for host tests.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const exfat_listing_cap: u32 = 32;
        pub const exfat_listing_name_cap: u32 = 80;
        pub const exfat_listing_attr_directory: u8 = 0x10;

        pub const NameCtx = extern struct {
            count: u32 = 0,
            names: [exfat_listing_cap][exfat_listing_name_cap]u8 = @splat(@splat(0)),
            attrs: [exfat_listing_cap]u8 = @splat(0),
            sizes: [exfat_listing_cap]u32 = @splat(0),
        };

        pub fn nameCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            const listing: *NameCtx = @ptrCast(@alignCast(ctx orelse return));
            if (listing.count < exfat_listing_cap) {
                const src = std.mem.sliceTo(name orelse return, 0);
                const copy_len = @min(src.len, exfat_listing_name_cap - 1);
                @memcpy(listing.names[listing.count][0..copy_len], src[0..copy_len]);
                listing.names[listing.count][copy_len] = 0;
                listing.attrs[listing.count] = attr;
                listing.sizes[listing.count] = @truncate(size);
            }
            listing.count += 1;
        }

        pub fn listNames(h: ?*C.Ra8FsMount, path: [:0]const u8, out: *NameCtx) u32 {
            out.* = .{};
            if (C.ra8_fs_listdir(h, path.ptr, @ptrCast(&nameCb), out) != C.k_ra8_ok) @panic("listdir failed");
            return out.count;
        }

        pub fn hasDir(ctx: *const NameCtx, name: []const u8) u8 {
            var i: u32 = 0;
            while (i < ctx.count) : (i += 1) {
                if (!std.mem.eql(u8, std.mem.sliceTo(&ctx.names[i], 0), name)) continue;
                return if ((ctx.attrs[i] & exfat_listing_attr_directory) != 0) 1 else 0;
            }
            return 0;
        }

        pub fn hasFile(ctx: *const NameCtx, name: []const u8) u8 {
            var i: u32 = 0;
            while (i < ctx.count) : (i += 1) {
                if (!std.mem.eql(u8, std.mem.sliceTo(&ctx.names[i], 0), name)) continue;
                return if ((ctx.attrs[i] & exfat_listing_attr_directory) == 0) 1 else 0;
            }
            return 0;
        }
    };
}
