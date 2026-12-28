//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build an atomic FAT16 font image through bounded filesystem streaming.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const host = @import("mkfontimg_host.zig");

const err = fw_core.err;

const k_block_size: u32 = 512;
const k_blocks_fat16: u32 = 8 * 1024;
const k_font_min_bytes: u64 = 16;
const k_font_cap: u64 = 4 * 1024 * 1024;

const k_bpb_off_bytspersec: usize = 11;
const k_bpb_off_secperclus: usize = 13;
const k_bpb_off_rsvdseccnt: usize = 14;
const k_bpb_off_numfats: usize = 16;
const k_bpb_off_rootentcnt: usize = 17;
const k_bpb_off_totsec16: usize = 19;
const k_bpb_off_secfat: usize = 22;
const k_bpb_secperclus: u8 = 1;
const k_bpb_rsvdseccnt: u16 = 1;
const k_bpb_numfats: u8 = 2;
const k_bpb_rootentcnt: u16 = 16;
const k_bpb_fatsz16: u16 = 32;

fn buildFat16Bpb(sector: *[k_block_size]u8) void {
    @memset(sector, 0);
    std.mem.writeInt(u16, sector[k_bpb_off_bytspersec..][0..2], @intCast(k_block_size), .little);
    sector[k_bpb_off_secperclus] = k_bpb_secperclus;
    std.mem.writeInt(u16, sector[k_bpb_off_rsvdseccnt..][0..2], k_bpb_rsvdseccnt, .little);
    sector[k_bpb_off_numfats] = k_bpb_numfats;
    std.mem.writeInt(u16, sector[k_bpb_off_rootentcnt..][0..2], k_bpb_rootentcnt, .little);
    std.mem.writeInt(u16, sector[k_bpb_off_totsec16..][0..2], @intCast(k_blocks_fat16), .little);
    std.mem.writeInt(u16, sector[k_bpb_off_secfat..][0..2], k_bpb_fatsz16, .little);
    sector[510] = 0x55;
    sector[511] = 0xAA;
}

fn mountImage(io: std.Io, image_out: []const u8, h: *host.Host, mount: *?*fw_fs.Mount) bool {
    if (!host.begin(io, image_out, k_blocks_fat16, k_block_size, h)) return false;
    var sector: [k_block_size]u8 = undefined;
    buildFat16Bpb(&sector);
    if (!host.seed(h, &sector)) {
        host.abort(h);
        return false;
    }
    if (fw_fs.abi.ra8_fs_mount(&h.backend, mount) != err.k_ra8_ok or h.disk.io_failed) {
        host.abort(h);
        return false;
    }
    return true;
}

fn finishImage(h: *host.Host, mount: *fw_fs.Mount) bool {
    if (fw_fs.abi.ra8_fs_unmount(mount) != err.k_ra8_ok or h.disk.io_failed) {
        host.abort(h);
        return false;
    }
    return host.commit(h);
}

fn runBlank(io: std.Io, image_out: []const u8) u8 {
    var h: host.Host = .{};
    var mount: ?*fw_fs.Mount = null;
    if (!mountImage(io, image_out, &h, &mount) or !finishImage(&h, mount.?)) {
        host.diag(io, "mkfontimg: blank image generation failed; destination preserved\n");
        return 1;
    }
    host.diag(io, "mkfontimg: wrote ");
    host.diag(io, image_out);
    host.diag(io, " (blank FAT16, no font)\n");
    return 0;
}

fn runFont(io: std.Io, font_in: []const u8, image_out: []const u8, card_name: [:0]const u8) u8 {
    var h: host.Host = .{};
    var mount: ?*fw_fs.Mount = null;
    if (!mountImage(io, image_out, &h, &mount)) {
        host.diag(io, "mkfontimg: cannot create or mount safe output\n");
        return 1;
    }
    var font_bytes: u64 = 0;
    if (!host.copy(&h, mount.?, font_in, card_name, k_font_min_bytes, k_font_cap, &font_bytes)) {
        _ = fw_fs.abi.ra8_fs_unmount(mount.?);
        host.abort(&h);
        host.diag(io, "mkfontimg: font changed, is invalid, or could not be copied exactly: ");
        host.diag(io, font_in);
        host.diag(io, "\n");
        return 1;
    }
    if (!finishImage(&h, mount.?)) {
        host.diag(io, "mkfontimg: publication failed; destination preserved\n");
        return 1;
    }
    host.diag(io, "mkfontimg: wrote ");
    host.diag(io, image_out);
    host.diag(io, " (");
    host.diag(io, card_name);
    host.diag(io, " = ");
    host.diagU64(io, font_bytes);
    host.diag(io, " bytes)\n");
    return 0;
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len >= 2 and std.mem.eql(u8, args[1], "--blank")) {
        if (args.len != 3) {
            host.diag(io, "usage: mkfontimg --blank <image-out>\n");
            return 2;
        }
        return runBlank(io, args[2]);
    }
    if (args.len < 3 or args.len > 4) {
        host.diag(io, "usage: mkfontimg <font-in> <image-out> [dest-name]\n");
        return 2;
    }
    const card_name: [:0]const u8 = if (args.len == 4) args[3] else "FONT.OTF";
    return runFont(io, args[1], args[2], card_name);
}

test "mkfontimg buildFat16Bpb encodes canonical FAT16 boot sector fields and 0x55AA signature" {
    const testing = std.testing;
    var sector: [k_block_size]u8 = @splat(0xCC);
    buildFat16Bpb(&sector);
    try testing.expectEqual(@as(u16, 512), std.mem.readInt(u16, sector[k_bpb_off_bytspersec..][0..2], .little));
    try testing.expectEqual(@as(u8, 1), sector[k_bpb_off_secperclus]);
    try testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, sector[k_bpb_off_rsvdseccnt..][0..2], .little));
    try testing.expectEqual(@as(u8, 2), sector[k_bpb_off_numfats]);
    try testing.expectEqual(@as(u16, 16), std.mem.readInt(u16, sector[k_bpb_off_rootentcnt..][0..2], .little));
    try testing.expectEqual(@as(u16, 8192), std.mem.readInt(u16, sector[k_bpb_off_totsec16..][0..2], .little));
    try testing.expectEqual(@as(u16, 32), std.mem.readInt(u16, sector[k_bpb_off_secfat..][0..2], .little));
    try testing.expectEqual(@as(u8, 0x55), sector[510]);
    try testing.expectEqual(@as(u8, 0xAA), sector[511]);
}
