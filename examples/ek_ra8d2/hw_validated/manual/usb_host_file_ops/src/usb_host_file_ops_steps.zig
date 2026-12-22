//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Console helpers + fw_fs file-op suite for the USB host file-ops app.

pub const k_ra8_ok: u16 = 0;
pub const k_ra8_err_invalid_size: u16 = 261;
pub const k_ra8_err_invalid_state: u16 = 260;
pub const k_ra8_err_not_found: u16 = 262;
pub const k_ra8_err_exists: u16 = 268;

pub const k_fileops_baud: u32 = 115200;
pub const k_fileops_idle_ms: u32 = 50;
pub const k_fileops_retry_ms: u32 = 5000;
pub const k_fileops_target_lun: u8 = 0;
const k_fileops_print_cap: usize = 160;
const k_fileops_sector_bytes: usize = 512;
const k_fileops_name_cap: usize = 64;
pub const k_fileops_hex_chars_u16: u8 = 4;
const k_fileops_hex_chars_u32: u8 = 8;
const k_fileops_dec_chars_u64: usize = 20;
const k_fileops_probe_tbl_off: u32 = 432;
const k_fileops_probe_tbl_len: u32 = 80;
const k_fileops_probe_head_len: u32 = 64;
const k_fileops_probe_row: u32 = 16;
const k_fileops_probe_lba_max: u32 = 3;

const k_ra8_board_led2: u8 = 1;
const k_ra8_fs_mode_read: u8 = 0;
const k_ra8_fs_attr_directory: u8 = 16;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_fs_type_fat16: u8 = 16;
const k_ra8_fs_type_fat32: u8 = 32;
const k_ra8_fs_type_exfat: u8 = 64;

const k_fileops_name_a = "USBTEST.TXT";
const k_fileops_name_b = "USBDONE.TXT";
const k_fileops_payload = "ra8d2 usb-hs host file-ops payload 0123456789 the quick brown fox\n";

const Ra8IoBlockdev = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8IoBlockdevUsbmscState = extern struct {
    lun: u8 = 0,
};

const Ra8FsBackend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, [*]u8) callconv(.c) u16 = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, [*]const u8) callconv(.c) u16 = null,
    get_capacity: ?*const fn (?*anyopaque, *u64, *u32) callconv(.c) u16 = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FsMount = extern struct {
    backend: Ra8FsBackend = .{},
    fs_type: u8 = 0,
    bytes_per_sector: u32 = 0,
    sectors_per_cluster: u32 = 0,
    reserved_sectors: u32 = 0,
    num_fats: u32 = 0,
    root_entries: u32 = 0,
    total_sectors: u64 = 0,
    fat_size_sectors: u32 = 0,
    root_cluster: u32 = 0,
    first_fat_lba: u64 = 0,
    first_root_lba: u64 = 0,
    first_data_lba: u64 = 0,
    count_of_clusters: u32 = 0,
    partition_base_lba: u64 = 0,
    in_use: u8 = 0,
    exfat_upcase_ok: u8 = 0,
};

comptime {
    if (@sizeOf(Ra8FsMount) != 112) @compileError("Ra8FsMount size mismatch");
    if (@offsetOf(Ra8FsMount, "fs_type") != 20) @compileError("Ra8FsMount type offset");
    if (@offsetOf(Ra8FsMount, "partition_base_lba") != 96) @compileError("Ra8FsMount base_lba offset");
}

const ListdirCtx = extern struct {
    want: ?[*:0]const u8 = null,
    avoid: ?[*:0]const u8 = null,
    found_want: u8 = 0,
    found_avoid: u8 = 0,
    count: u32 = 0,
};

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_io_blockdev_usbmsc_init(dev: *Ra8IoBlockdev, state: *Ra8IoBlockdevUsbmscState, lun: u8) callconv(.c) u16;
extern fn ra8_io_blockdev_as_fs_backend(dev: *Ra8IoBlockdev, out_backend: *Ra8FsBackend) callconv(.c) u16;
extern fn ra8_io_blockdev_read(dev: *Ra8IoBlockdev, lba: u64, count: u32, buf: [*]u8) callconv(.c) u16;
extern fn ra8_fs_mount(backend: *const Ra8FsBackend, out_mount: *?*Ra8FsMount) callconv(.c) u16;
extern fn ra8_fs_open(mount: *Ra8FsMount, path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) callconv(.c) u16;
extern fn ra8_fs_read(file: *anyopaque, buf: [*]u8, len: u32, out_read: *u32) callconv(.c) u16;
extern fn ra8_fs_close(file: *anyopaque) callconv(.c) u16;
extern fn ra8_fs_write_file(mount: *Ra8FsMount, path: [*:0]const u8, data: [*]const u8, len: u32) callconv(.c) u16;
extern fn ra8_fs_listdir(mount: *Ra8FsMount, path: [*:0]const u8, cb: *const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void, ctx: ?*anyopaque) callconv(.c) u16;
extern fn ra8_fs_unlink(mount: *Ra8FsMount, path: [*:0]const u8) callconv(.c) u16;
extern fn ra8_fs_rename(mount: *Ra8FsMount, old_path: [*:0]const u8, new_path: [*:0]const u8) callconv(.c) u16;

var s_fileops_usb_dev = Ra8IoBlockdev{};
var s_fileops_usb_state = Ra8IoBlockdevUsbmscState{};
var s_read_buf: [k_fileops_sector_bytes]u8 = @splat(0);
var s_probe_buf: [k_fileops_sector_bytes]u8 = @splat(0);

fn nibbleToHex(nibble: u32) u8 {
    const low: u8 = @intCast(nibble & 0xF);
    return if (low < 10) '0' + low else 'A' + (low - 10);
}

fn strLen(text: [*:0]const u8) usize {
    var len: usize = 0;
    while (len < k_fileops_print_cap and text[len] != 0) : (len += 1) {}
    return len;
}

fn nameEq(a: [*:0]const u8, b: [*:0]const u8) bool {
    var i: usize = 0;
    while (i < k_fileops_name_cap) : (i += 1) {
        if (a[i] != b[i]) return false;
        if (a[i] == 0) return true;
    }
    return false;
}

pub fn print(text: [*:0]const u8) u16 {
    return ra8_board_uart_console_write(text, strLen(text));
}

pub fn printDec(value: u64) u16 {
    var scratch: [k_fileops_dec_chars_u64]u8 = @splat(0);
    var out: [k_fileops_dec_chars_u64]u8 = @splat(0);
    if (value == 0) {
        out[0] = '0';
        return ra8_board_uart_console_write(&out, 1);
    }
    var count: usize = 0;
    var v = value;
    while (v != 0 and count < k_fileops_dec_chars_u64) : (count += 1) {
        scratch[count] = '0' + @as(u8, @intCast(v % 10));
        v /= 10;
    }
    for (0..count) |i| {
        out[i] = scratch[count - 1 - i];
    }
    return ra8_board_uart_console_write(&out, count);
}

pub fn printHex(value: u32, digits: u8) u16 {
    var out: [k_fileops_hex_chars_u32]u8 = @splat(0);
    const width: usize = @min(digits, k_fileops_hex_chars_u32);
    for (0..width) |i| {
        const shift: u5 = @intCast((width - 1 - i) * 4);
        out[i] = nibbleToHex((value >> shift) & 0xF);
    }
    return ra8_board_uart_console_write(&out, width);
}

pub fn printFail(what: [*:0]const u8, err: u16) u16 {
    var e = print("ra8d2 fileops: FAIL ");
    if (e != k_ra8_ok) return e;
    e = print(what);
    if (e != k_ra8_ok) return e;
    e = print(" err=0x");
    if (e != k_ra8_ok) return e;
    e = printHex(err, k_fileops_hex_chars_u32);
    if (e != k_ra8_ok) return e;
    return print("\n");
}

fn fsTypeName(fs_type: u8) [*:0]const u8 {
    return switch (fs_type) {
        k_ra8_fs_type_fat12 => "fat12",
        k_ra8_fs_type_fat16 => "fat16",
        k_ra8_fs_type_fat32 => "fat32",
        k_ra8_fs_type_exfat => "exfat",
        else => "unknown",
    };
}

pub fn mountVolume(out_mount: *?*Ra8FsMount) u16 {
    var err = ra8_io_blockdev_usbmsc_init(&s_fileops_usb_dev, &s_fileops_usb_state, k_fileops_target_lun);
    if (err != k_ra8_ok) {
        _ = printFail("blockdev", err);
        return err;
    }
    var backend = Ra8FsBackend{};
    err = ra8_io_blockdev_as_fs_backend(&s_fileops_usb_dev, &backend);
    if (err != k_ra8_ok) {
        _ = printFail("backend", err);
        return err;
    }
    err = ra8_fs_mount(&backend, out_mount);
    if (err != k_ra8_ok) {
        _ = printFail("mount", err);
        return err;
    }
    const mount = out_mount.* orelse return k_ra8_err_invalid_state;
    err = print("ra8d2 fileops: mounted fs=");
    if (err != k_ra8_ok) return err;
    err = print(fsTypeName(mount.fs_type));
    if (err != k_ra8_ok) return err;
    err = print(" base_lba=");
    if (err != k_ra8_ok) return err;
    err = printDec(mount.partition_base_lba);
    if (err != k_ra8_ok) return err;
    return print("\n");
}

fn listdirCb(name: [*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    const c: *ListdirCtx = @ptrCast(@alignCast(ctx orelse return));
    c.count +%= 1;
    _ = print("ra8d2 fileops:   - ");
    _ = print(name);
    if ((attr & k_ra8_fs_attr_directory) != 0) {
        _ = print(" <dir>");
    } else {
        _ = print(" size=");
        _ = printDec(size);
    }
    _ = print("\n");
    if (c.want) |w| {
        if (nameEq(name, w)) c.found_want = 1;
    }
    if (c.avoid) |a| {
        if (nameEq(name, a)) c.found_avoid = 1;
    }
}

fn stepListdir(mount: *Ra8FsMount, want: ?[*:0]const u8, avoid: ?[*:0]const u8) u16 {
    var ctx = ListdirCtx{ .want = want, .avoid = avoid };
    var err = print("ra8d2 fileops: -- listdir / --\n");
    if (err != k_ra8_ok) return err;
    err = ra8_fs_listdir(mount, "/", listdirCb, &ctx);
    if (err != k_ra8_ok) {
        _ = printFail("listdir", err);
        return err;
    }
    err = print("ra8d2 fileops: entries=");
    if (err != k_ra8_ok) return err;
    err = printDec(ctx.count);
    if (err != k_ra8_ok) return err;
    err = print("\n");
    if (err != k_ra8_ok) return err;
    if (want != null and ctx.found_want == 0) {
        _ = printFail("listdir expected-name missing", k_ra8_err_not_found);
        return k_ra8_err_not_found;
    }
    if (avoid != null and ctx.found_avoid != 0) {
        _ = printFail("listdir stale-name present", k_ra8_err_exists);
        return k_ra8_err_exists;
    }
    return k_ra8_ok;
}

fn readBack(mount: *Ra8FsMount, path: [*:0]const u8) u16 {
    var file: ?*anyopaque = null;
    var err = ra8_fs_open(mount, path, k_ra8_fs_mode_read, &file);
    if (err != k_ra8_ok) {
        _ = printFail("open for read-back", err);
        return err;
    }
    const fh = file orelse return k_ra8_err_invalid_state;
    var got: u32 = 0;
    err = ra8_fs_read(fh, &s_read_buf, s_read_buf.len, &got);
    _ = ra8_fs_close(fh);
    if (err != k_ra8_ok) {
        _ = printFail("read", err);
        return err;
    }
    if (got != k_fileops_payload.len) {
        _ = printFail("read-back length", k_ra8_err_invalid_size);
        return k_ra8_err_invalid_size;
    }
    for (k_fileops_payload, 0..) |expected, i| {
        if (s_read_buf[i] != expected) {
            _ = printFail("read-back content", k_ra8_err_invalid_state);
            return k_ra8_err_invalid_state;
        }
    }
    return k_ra8_ok;
}

fn expectAbsent(mount: *Ra8FsMount, path: [*:0]const u8) u16 {
    var file: ?*anyopaque = null;
    const err = ra8_fs_open(mount, path, k_ra8_fs_mode_read, &file);
    if (err == k_ra8_ok) {
        if (file) |fh| _ = ra8_fs_close(fh);
        _ = printFail("name still present", k_ra8_err_exists);
        return k_ra8_err_exists;
    }
    if (err != k_ra8_err_not_found) {
        _ = printFail("absence lookup", err);
        return err;
    }
    return k_ra8_ok;
}

fn stepWrite(mount: *Ra8FsMount) u16 {
    var err = print("ra8d2 fileops: [3/9] write USBTEST.TXT len=");
    if (err != k_ra8_ok) return err;
    err = printDec(k_fileops_payload.len);
    if (err != k_ra8_ok) return err;
    err = print("\n");
    if (err != k_ra8_ok) return err;
    err = ra8_fs_write_file(mount, k_fileops_name_a, k_fileops_payload.ptr, k_fileops_payload.len);
    if (err != k_ra8_ok) {
        _ = printFail("write", err);
        return err;
    }
    return k_ra8_ok;
}

pub fn suiteCreate(mount: *Ra8FsMount) u16 {
    var err = print("ra8d2 fileops: [1/9] cleanup leftovers\n");
    if (err != k_ra8_ok) return err;
    _ = ra8_fs_unlink(mount, k_fileops_name_a);
    _ = ra8_fs_unlink(mount, k_fileops_name_b);
    _ = ra8_board_led_toggle(k_ra8_board_led2);

    err = print("ra8d2 fileops: [2/9] baseline root listing\n");
    if (err != k_ra8_ok) return err;
    err = stepListdir(mount, null, null);
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_toggle(k_ra8_board_led2);

    err = stepWrite(mount);
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_toggle(k_ra8_board_led2);

    err = print("ra8d2 fileops: [4/9] read back + verify payload\n");
    if (err != k_ra8_ok) return err;
    err = readBack(mount, k_fileops_name_a);
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_toggle(k_ra8_board_led2);

    err = print("ra8d2 fileops: [5/9] listdir must show USBTEST.TXT\n");
    if (err != k_ra8_ok) return err;
    err = stepListdir(mount, k_fileops_name_a, null);
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_toggle(k_ra8_board_led2);
    return k_ra8_ok;
}

pub fn suiteMutate(mount: *Ra8FsMount) u16 {
    var err = print("ra8d2 fileops: [6/9] rename USBTEST.TXT -> USBDONE.TXT\n");
    if (err != k_ra8_ok) return err;
    err = ra8_fs_rename(mount, k_fileops_name_a, k_fileops_name_b);
    if (err != k_ra8_ok) {
        _ = printFail("rename", err);
        return err;
    }
    _ = ra8_board_led_toggle(k_ra8_board_led2);

    err = print("ra8d2 fileops: [7/9] old name gone, new name intact\n");
    if (err != k_ra8_ok) return err;
    err = expectAbsent(mount, k_fileops_name_a);
    if (err != k_ra8_ok) return err;
    err = readBack(mount, k_fileops_name_b);
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_toggle(k_ra8_board_led2);

    err = print("ra8d2 fileops: [8/9] listdir must show USBDONE.TXT only\n");
    if (err != k_ra8_ok) return err;
    err = stepListdir(mount, k_fileops_name_b, k_fileops_name_a);
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_toggle(k_ra8_board_led2);

    err = print("ra8d2 fileops: [9/9] unlink USBDONE.TXT\n");
    if (err != k_ra8_ok) return err;
    err = ra8_fs_unlink(mount, k_fileops_name_b);
    if (err != k_ra8_ok) {
        _ = printFail("unlink", err);
        return err;
    }
    err = expectAbsent(mount, k_fileops_name_b);
    if (err != k_ra8_ok) return err;
    err = stepListdir(mount, null, k_fileops_name_b);
    if (err != k_ra8_ok) return err;
    _ = ra8_board_led_toggle(k_ra8_board_led2);
    return k_ra8_ok;
}

fn dumpRows(data: [*]const u8, offset: u32, len: u32) void {
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        if ((i % k_fileops_probe_row) == 0) {
            _ = print("ra8d2 fileops:   0x");
            _ = printHex(offset + i, k_fileops_hex_chars_u16);
            _ = print(":");
        }
        _ = print(" ");
        _ = printHex(data[offset + i], 2);
        if ((i % k_fileops_probe_row) == (k_fileops_probe_row - 1)) {
            _ = print("\n");
        }
    }
}

pub fn probeLayout() void {
    var lba: u32 = 0;
    while (lba < k_fileops_probe_lba_max) : (lba += 1) {
        if (ra8_io_blockdev_read(&s_fileops_usb_dev, lba, 1, &s_probe_buf) != k_ra8_ok) {
            _ = print("ra8d2 fileops: probe read failed\n");
            return;
        }
        _ = print("ra8d2 fileops: probe lba=");
        _ = printDec(lba);
        _ = print("\n");
        if (lba == 0) {
            dumpRows(&s_probe_buf, k_fileops_probe_tbl_off, k_fileops_probe_tbl_len);
        } else {
            dumpRows(&s_probe_buf, 0, k_fileops_probe_head_len);
        }
    }
}
