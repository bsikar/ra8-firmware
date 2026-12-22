const std = @import("std");

const k_ra8_ok: u32 = 0;
const k_ra8_err_invalid_size: u32 = 0x105;
const k_ra8_err_checksum_mismatch: u32 = 0x502;
const k_ra8_fs_mode_read: u8 = 0;
const k_ra8_fs_mode_write: u8 = 1;

const k_max_payload: usize = 512;
const k_seed_mul: u32 = 7;
const k_seed_add: u32 = 1;
const k_note_base: u32 = 65;
const k_note_mod: u32 = 26;

pub const RoundtripParams = extern struct {
    vfs_prefix: [*:0]const u8,
    fat_type: u8,
    volume_label: [*:0]const u8,
    log_tag: [*:0]const u8,
    root_file: [*:0]const u8,
    root_path: [*:0]const u8,
    root_bytes: u32,
    subdir_path: [*:0]const u8,
    subdir_file: [*:0]const u8,
    subdir_bytes: u32,
};

pub const Ra8FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

extern fn ra8_log_emit_error_val(tag: [*:0]const u8, msg: [*:0]const u8, val: u32) callconv(.c) void;
inline fn ra8_io_blockdev_as_fs_backend(bd: *const anyopaque, be: *anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_as_fs_backend(bd: *const anyopaque, be: *anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_as_fs_backend(bd, be));
}
inline fn ra8_fs_format(be: *const anyopaque, opts: *const Ra8FsFormatOpts) u32 {
    const Abi = struct {
        extern fn ra8_fs_format(be: *const anyopaque, opts: *const Ra8FsFormatOpts) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_format(be, opts));
}
inline fn ra8_fs_mount(be: *const anyopaque, out: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_fs_mount(be: *const anyopaque, out: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_mount(be, out));
}
inline fn ra8_io_vfs_mount(prefix: [*:0]const u8, mnt: ?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_io_vfs_mount(prefix: [*:0]const u8, mnt: ?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_vfs_mount(prefix, mnt));
}
inline fn ra8_fs_write_file(mnt: ?*anyopaque, name: [*:0]const u8, data: [*]const u8, len: u32) u32 {
    const Abi = struct {
        extern fn ra8_fs_write_file(mnt: ?*anyopaque, name: [*:0]const u8, data: [*]const u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_write_file(mnt, name, data, len));
}
inline fn ra8_io_vfs_mkdir(path: [*:0]const u8) u32 {
    const Abi = struct {
        extern fn ra8_io_vfs_mkdir(path: [*:0]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_vfs_mkdir(path));
}
inline fn ra8_io_vfs_open(path: [*:0]const u8, mode: u8, out_f: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_io_vfs_open(path: [*:0]const u8, mode: u8, out_f: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_vfs_open(path, mode, out_f));
}
inline fn ra8_fs_write(f: ?*anyopaque, data: [*]const u8, len: u32) u32 {
    const Abi = struct {
        extern fn ra8_fs_write(f: ?*anyopaque, data: [*]const u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_write(f, data, len));
}
inline fn ra8_fs_read(f: ?*anyopaque, buf: [*]u8, len: u32, out_got: *u32) u32 {
    const Abi = struct {
        extern fn ra8_fs_read(f: ?*anyopaque, buf: [*]u8, len: u32, out_got: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_read(f, buf, len, out_got));
}
inline fn ra8_fs_close(f: ?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_fs_close(f: ?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_close(f));
}

var s_payload: [k_max_payload]u8 = @splat(0);
var s_readback: [k_max_payload]u8 = @splat(0);

pub fn check(e: u32, tag: [*:0]const u8, msg: [*:0]const u8) u32 {
    if (e != k_ra8_ok) ra8_log_emit_error_val(tag, msg, e);
    return e;
}

fn fillLinear(len: u32) void {
    for (0..len) |i| {
        s_payload[i] = @truncate(i * k_seed_mul + k_seed_add);
    }
}

fn fillAlpha(len: u32) void {
    for (0..len) |i| {
        s_payload[i] = @truncate(k_note_base + (i % k_note_mod));
    }
}

fn readVerify(path: [*:0]const u8, len: u32, tag: [*:0]const u8) u32 {
    var rf: ?*anyopaque = null;
    const e = check(ra8_io_vfs_open(path, k_ra8_fs_mode_read, &rf), tag, "open r");
    if (e != k_ra8_ok) return e;
    s_readback = @splat(0);
    var got: u32 = 0;
    const err = ra8_fs_read(rf, &s_readback, len, &got);
    _ = ra8_fs_close(rf);
    if (err != k_ra8_ok) return err;
    if (got != len) return k_ra8_err_invalid_size;
    if (!std.mem.eql(u8, s_payload[0..len], s_readback[0..len])) return k_ra8_err_checksum_mismatch;
    return k_ra8_ok;
}

pub fn roundtripMount(bd: *anyopaque, p: *const RoundtripParams, be: *anyopaque, out_mount: *?*anyopaque) u32 {
    out_mount.* = null;
    var e = check(ra8_io_blockdev_as_fs_backend(bd, be), p.log_tag, "fs bridge");
    if (e != k_ra8_ok) return e;
    const opts = Ra8FsFormatOpts{ .type = p.fat_type, .label = p.volume_label };
    e = check(ra8_fs_format(be, &opts), p.log_tag, "format");
    if (e != k_ra8_ok) return e;
    var mnt: ?*anyopaque = null;
    e = check(ra8_fs_mount(be, &mnt), p.log_tag, "mount");
    if (e != k_ra8_ok) return e;
    e = check(ra8_io_vfs_mount(p.vfs_prefix, mnt), p.log_tag, "vfs mount");
    if (e != k_ra8_ok) return e;
    out_mount.* = mnt;
    return k_ra8_ok;
}

pub fn roundtripRootFile(mnt: ?*anyopaque, p: *const RoundtripParams) u32 {
    if (p.root_bytes > k_max_payload) return k_ra8_err_invalid_size;
    fillLinear(p.root_bytes);
    const e = check(ra8_fs_write_file(mnt, p.root_file, &s_payload, p.root_bytes), p.log_tag, "write");
    if (e != k_ra8_ok) return e;
    return readVerify(p.root_path, p.root_bytes, p.log_tag);
}

pub fn roundtripSubdirFile(p: *const RoundtripParams) u32 {
    if (p.subdir_bytes > k_max_payload) return k_ra8_err_invalid_size;
    var e = check(ra8_io_vfs_mkdir(p.subdir_path), p.log_tag, "mkdir");
    if (e != k_ra8_ok) return e;
    fillAlpha(p.subdir_bytes);
    var wf: ?*anyopaque = null;
    e = check(ra8_io_vfs_open(p.subdir_file, k_ra8_fs_mode_write, &wf), p.log_tag, "open w");
    if (e != k_ra8_ok) return e;
    const werr = ra8_fs_write(wf, &s_payload, p.subdir_bytes);
    e = check(ra8_fs_close(wf), p.log_tag, "close w");
    if (e != k_ra8_ok) return e;
    e = check(werr, p.log_tag, "write");
    if (e != k_ra8_ok) return e;
    return readVerify(p.subdir_file, p.subdir_bytes, p.log_tag);
}
