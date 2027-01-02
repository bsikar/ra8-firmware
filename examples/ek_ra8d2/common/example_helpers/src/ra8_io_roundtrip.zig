const std = @import("std");
const io = @import("ra8_io");
const fs = @import("fw_fs");
const core = @import("fw_core");

const ok: u32 = 0;
const invalid_size: u32 = 0x105;
const checksum_mismatch: u32 = 0x502;
const ra8_fs_mode_read: u8 = 0;
const ra8_fs_mode_write: u8 = 1;

const max_payload: usize = 512;
const seed_mul: u32 = 7;
const seed_add: u32 = 1;
const note_base: u32 = 65;
const note_mod: u32 = 26;

pub const RoundtripParams = struct {
    vfs_prefix: [:0]const u8,
    fat_type: u8,
    volume_label: [:0]const u8,
    log_tag: [:0]const u8,
    root_file: [:0]const u8,
    root_path: [:0]const u8,
    root_bytes: u32,
    subdir_path: [:0]const u8,
    subdir_file: [:0]const u8,
    subdir_bytes: u32,
};

pub const Ra8FsFormatOpts = fs.FormatOpts;

const ra8_log_emit_error_val = core.log.emitErrorVal;
const ra8_io_vfs_mount = io.vfs.mount;
const ra8_fs_write_file = fs.writeFile;
const ra8_io_vfs_mkdir = io.vfs.mkdir;
const ra8_io_vfs_open = io.vfs.open;

var payload: [max_payload]u8 = @splat(0);
var readback: [max_payload]u8 = @splat(0);

pub fn check(e: u32, tag: [:0]const u8, msg: [:0]const u8) u32 {
    if (e != ok) ra8_log_emit_error_val(tag.ptr, msg.ptr, e);
    return e;
}

fn fillLinear(len: u32) void {
    for (0..len) |i| {
        payload[i] = @truncate(i * seed_mul + seed_add);
    }
}

fn fillAlpha(len: u32) void {
    for (0..len) |i| {
        payload[i] = @truncate(note_base + (i % note_mod));
    }
}

fn readVerify(path: []const u8, len: u32, tag: [:0]const u8) u32 {
    var rf: ?*anyopaque = null;
    const e = check(ra8_io_vfs_open(path, ra8_fs_mode_read, &rf), tag, "open r");
    if (e != ok) return e;
    const fp: *fs.File = @ptrCast(@alignCast(rf orelse return invalid_size));
    readback = @splat(0);
    var got: u32 = 0;
    const err = fs.read(fp, readback[0..len], &got);
    _ = fs.close(fp);
    if (err != ok) return err;
    if (got != len) return invalid_size;
    if (!std.mem.eql(u8, payload[0..len], readback[0..len])) return checksum_mismatch;
    return ok;
}

pub fn roundtripMount(bd: *const io.Blockdev, p: *const RoundtripParams, be: *fs.Backend, out_mount: *?*fs.Mount) u32 {
    out_mount.* = null;
    var e = check(io.blockdev.asFsBackend(bd, be), p.log_tag, "fs bridge");
    if (e != ok) return e;
    const opts = fs.FormatOpts{ .type = @fromBackingInt(p.fat_type), .label = p.volume_label };
    e = check(fs.format(be, &opts), p.log_tag, "format");
    if (e != ok) return e;
    var mnt: ?*fs.Mount = null;
    e = check(fs.mount(be, &mnt), p.log_tag, "mount");
    if (e != ok) return e;
    e = check(ra8_io_vfs_mount(p.vfs_prefix, mnt), p.log_tag, "vfs mount");
    if (e != ok) return e;
    out_mount.* = mnt;
    return ok;
}

pub fn roundtripRootFile(mnt: ?*fs.Mount, p: *const RoundtripParams) u32 {
    if (p.root_bytes > max_payload) return invalid_size;
    const m = mnt orelse return invalid_size;
    fillLinear(p.root_bytes);
    const e = check(ra8_fs_write_file(m, p.root_file, payload[0..p.root_bytes]), p.log_tag, "write");
    if (e != ok) return e;
    return readVerify(p.root_path, p.root_bytes, p.log_tag);
}

pub fn roundtripSubdirFile(p: *const RoundtripParams) u32 {
    if (p.subdir_bytes > max_payload) return invalid_size;
    var e = check(ra8_io_vfs_mkdir(p.subdir_path), p.log_tag, "mkdir");
    if (e != ok) return e;
    fillAlpha(p.subdir_bytes);
    var wf: ?*anyopaque = null;
    e = check(ra8_io_vfs_open(p.subdir_file, ra8_fs_mode_write, &wf), p.log_tag, "open w");
    if (e != ok) return e;
    const fp: *fs.File = @ptrCast(@alignCast(wf orelse return invalid_size));
    const werr = fs.write(fp, payload[0..p.subdir_bytes]);
    e = check(fs.close(fp), p.log_tag, "close w");
    if (e != ok) return e;
    e = check(werr, p.log_tag, "write");
    if (e != ok) return e;
    return readVerify(p.subdir_file, p.subdir_bytes, p.log_tag);
}
