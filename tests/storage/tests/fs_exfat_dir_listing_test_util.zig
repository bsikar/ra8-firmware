// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Bounded exFAT directory-listing assertions for host tests.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_exfat_listing_cap: u32 = 32;
        pub const k_exfat_listing_name_cap: u32 = 80;
        pub const k_exfat_listing_attr_directory: u8 = 0x10;

        pub const name_ctx_t = extern struct {
            count: u32 = 0,
            names: [k_exfat_listing_cap][k_exfat_listing_name_cap]u8 = @splat(@splat(0)),
            attrs: [k_exfat_listing_cap]u8 = @splat(0),
            sizes: [k_exfat_listing_cap]u32 = @splat(0),
        };

        pub fn internal_name_cb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            const listing: *name_ctx_t = @ptrCast(@alignCast(ctx orelse return));
            if (listing.count < k_exfat_listing_cap) {
                const src = std.mem.span(name orelse return);
                const copy_len = @min(src.len, k_exfat_listing_name_cap - 1);
                @memcpy(listing.names[listing.count][0..copy_len], src[0..copy_len]);
                listing.names[listing.count][copy_len] = 0;
                listing.attrs[listing.count] = attr;
                listing.sizes[listing.count] = @truncate(size);
            }
            listing.count += 1;
        }

        pub fn internal_list_names(h: ?*C.ra8_fs_mount_t, path: [*:0]const u8, out: *name_ctx_t) u32 {
            out.* = .{};
            if (C.ra8_fs_listdir(h, path, @ptrCast(&internal_name_cb), out) != C.k_ra8_ok) @panic("listdir failed");
            return out.count;
        }

        pub fn internal_has_dir(ctx: *const name_ctx_t, name: [*:0]const u8) u8 {
            const want = std.mem.span(name);
            var i: u32 = 0;
            while (i < ctx.count) : (i += 1) {
                if (!std.mem.eql(u8, std.mem.sliceTo(&ctx.names[i], 0), want)) continue;
                return if ((ctx.attrs[i] & k_exfat_listing_attr_directory) != 0) 1 else 0;
            }
            return 0;
        }

        pub fn internal_has_file(ctx: *const name_ctx_t, name: [*:0]const u8) u8 {
            const want = std.mem.span(name);
            var i: u32 = 0;
            while (i < ctx.count) : (i += 1) {
                if (!std.mem.eql(u8, std.mem.sliceTo(&ctx.names[i], 0), want)) continue;
                return if ((ctx.attrs[i] & k_exfat_listing_attr_directory) == 0) 1 else 0;
            }
            return 0;
        }
    };
}
