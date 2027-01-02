//! Portable fw_fs VFS adapter demo over RAM disk + FAT12.

const std = @import("std");
const board = @import("ra8_board");
const core = @import("fw_core");
const io = @import("ra8_io");
const hal = @import("ra8_hal");
const fs = @import("fw_fs");
const if_api = @import("fw_if_api");
const if_ra8_vfs = @import("if_ra8_vfs");

const uart_chan: u8 = 8;
const console_baud_val: u32 = 115200;
const disk_blocks: u32 = 512;
const block_bytes: usize = 512;
const file_work: usize = 64;
const txn_work: usize = 2048;
const dir_work: usize = 1024;
const list_cap: u32 = 8;
const ok: u16 = 0;
const invalid_arg: u16 = 259;
const access_denied: u16 = 274;
const ra8_fs_type_fat12 = fs.fs_type_fat12;
const fw_fs_node_file: u8 = if_api.err.node_file;
const fw_fs_open_read: u8 = if_api.err.open_read;
const fw_fs_open_write_truncate: u8 = if_api.err.open_write_truncate;
const fw_fs_txn_create_new: u8 = if_api.err.txn_create_new;
const fw_fs_cap_namespace: u32 = if_api.err.cap_namespace;
const fw_fs_cap_stream: u32 = if_api.err.cap_stream;
const fw_fs_cap_atomic_replace: u32 = if_api.err.cap_atomic_replace;
const fw_fs_cap_durable_file_sync: u32 = if_api.err.cap_durable_file_sync;
const fw_fs_cap_durable_directory_sync: u32 = if_api.err.cap_durable_directory_sync;
const fw_fs_cap_transactions: u32 = if_api.err.cap_transactions;
const fw_fs_cap_symlinks: u32 = if_api.err.cap_symlinks;

const Ra8Err = u16;
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const FwFsCaps = if_api.err.Caps;
const FwFs = if_api.fs.Fs;
const FwFsRa8VfsState = if_ra8_vfs.State;
const FwFsRa8VfsCfg = if_ra8_vfs.Config;
const FwFsFile = if_api.fs.File;
const FwFsDir = if_api.fs.Dir;
const FwFsTransaction = if_api.fs.Transaction;
const FwFsStat = if_api.err.Stat;
const FwFsDirentValue = if_api.err.DirentValue;

const ra8_log_init = core.log.init;
const ra8_sci_flush = hal.sci.flush;
const ra8_fs_unmount = fs.unmount;
const ra8_io_vfs_init = io.vfs.init;
const ra8_io_vfs_mount = io.vfs.mount;
const ra8_io_vfs_unmount = io.vfs.unmount;
const fw_fs_ra8_vfs_init = if_ra8_vfs.fw_fs_ra8_vfs_init;
const fw_fs_get_caps = if_api.fs.fw_fs_get_caps;
const fw_fs_mkdir = if_api.fs.fw_fs_mkdir;
const fw_fs_stat = if_api.fs.fw_fs_stat;
const fw_fs_unlink = if_api.fs.fw_fs_unlink;
const fw_fs_open = if_api.fs.fw_fs_open;
const fw_fs_read = if_api.fs.fw_fs_read;
const fw_fs_write = if_api.fs.fw_fs_write;
const fw_fs_close = if_api.fs.fw_fs_close;
const fw_fs_dir_open = if_api.fs.fw_fs_dir_open;
const fw_fs_dir_next = if_api.fs.fw_fs_dir_next;
const fw_fs_dir_close = if_api.fs.fw_fs_dir_close;
const fw_fs_transaction_begin = if_api.fs.fw_fs_transaction_begin;
const fw_fs_transaction_write = if_api.fs.fw_fs_transaction_write;
const fw_fs_transaction_validate = if_api.fs.fw_fs_transaction_validate;
const fw_fs_transaction_commit = if_api.fs.fw_fs_transaction_commit;
const fw_fs_transaction_abort = if_api.fs.fw_fs_transaction_abort;

const payload = [_]u8{ 0x52, 0x41, 0x38, 0x2D, 0x56, 0x46, 0x53 };
const staged_val = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
const dir = "/books";
const file_val = "/books/a.bin";
const leaf = "a.bin";
const published_val = "/books/staged.bin";
const escape = "/../escape";
const mount_name_val = "ram";

var disk: [disk_blocks * block_bytes]u8 = @splat(0);
var file_work_state: [file_work]u8 align(8) = @splat(0);
var dir_work_state: [dir_work]u8 align(8) = @splat(0);
var txn_work_state: [txn_work]u8 align(8) = @splat(0);
var blockdev: io.Blockdev = .{};
var ram_state: io.BlockdevRamState = .{};
var backend_state: fs.Backend = .{};
var mount_state: ?*fs.Mount = null;
var fs_state: FwFs = .{};
var adapter: FwFsRa8VfsState = .{};
var uart: io.Stream = .{};

fn printStr(text: []const u8) void {
    _ = io.stream.puts(&uart, text);
}

fn bindVolume() Ra8Err {
    var err = io.blockdev_ram.init(&blockdev, &ram_state, &disk, disk_blocks, false);
    if (err != ok) return err;
    err = io.blockdev.asFsBackend(&blockdev, &backend_state);
    if (err != ok) return err;
    const fmt = fs.FormatOpts{ .type = ra8_fs_type_fat12, .label = "PORT" };
    err = fs.format(&backend_state, &fmt);
    if (err != ok) return err;
    err = fs.mount(&backend_state, &mount_state);
    if (err != ok) return err;
    err = ra8_io_vfs_init();
    if (err != ok) return err;
    const m = mount_state orelse return invalid_arg;
    err = ra8_io_vfs_mount(mount_name_val, m);
    if (err != ok) return err;
    const cfg = FwFsRa8VfsCfg{ .mount_name = mount_name_val, .mount = m };
    return fw_fs_ra8_vfs_init(&fs_state, &adapter, &cfg);
}

fn isAligned(work: [*]const u8, alignment: u8) bool {
    if (alignment == 0) return true;
    return (@intFromPtr(work) % @as(usize, alignment)) == 0;
}

fn checkCaps() Ra8Err {
    var caps = FwFsCaps{};
    const err = fw_fs_get_caps(&fs_state, &caps);
    if (err != ok) return err;
    const required = fw_fs_cap_namespace | fw_fs_cap_stream | fw_fs_cap_atomic_replace | fw_fs_cap_transactions;
    const refused = fw_fs_cap_durable_file_sync | fw_fs_cap_durable_directory_sync | fw_fs_cap_symlinks;
    const honest = (caps.flags & required) == required and (caps.flags & refused) == 0;
    const fits = caps.file_workspace_bytes <= file_work and caps.transaction_workspace_bytes <= txn_work and caps.directory_workspace_bytes <= dir_work;
    const aligned = isAligned(&file_work_state, caps.file_workspace_align) and isAligned(&txn_work_state, caps.transaction_workspace_align) and isAligned(&dir_work_state, caps.directory_workspace_align);
    return if (honest and fits and aligned) ok else invalid_arg;
}

fn roundTrip() Ra8Err {
    @memset(&file_work_state, 0);
    var err = fw_fs_mkdir(&fs_state.names, dir);
    if (err != ok) return err;
    var file = FwFsFile{};
    err = fw_fs_open(&fs_state.streams, file_val, fw_fs_open_write_truncate, &file, &file_work_state, file_work_state.len);
    if (err != ok) return err;
    var written: u32 = 0;
    err = fw_fs_write(&file, &payload, payload.len, &written);
    const closed = fw_fs_close(&file);
    if (err != ok) return err;
    if (closed != ok) return closed;
    if (written != payload.len) return invalid_arg;

    err = fw_fs_open(&fs_state.streams, file_val, fw_fs_open_read, &file, &file_work_state, file_work_state.len);
    if (err != ok) return err;
    var actual: [payload.len]u8 = @splat(0);
    var got: u32 = 0;
    err = fw_fs_read(&file, &actual, actual.len, &got);
    const reclosed = fw_fs_close(&file);
    if (err != ok) return err;
    if (reclosed != ok) return reclosed;
    if (got != payload.len) return invalid_arg;
    for (actual, payload) |a, b| if (a != b) return invalid_arg;
    var stat = FwFsStat{};
    err = fw_fs_stat(&fs_state.names, file_val, &stat);
    if (err != ok) return err;
    return if (stat.exists and stat.node_type == fw_fs_node_file and stat.size_bytes == payload.len) ok else invalid_arg;
}

fn cstrEq(buf: []const u8, literal: []const u8) bool {
    return std.mem.eql(u8, std.mem.sliceTo(buf, 0), literal);
}

fn walkDir() Ra8Err {
    @memset(&dir_work_state, 0);
    var cursor = FwFsDir{};
    var err = fw_fs_dir_open(&fs_state.names, dir, &cursor, &dir_work_state, dir_work_state.len);
    if (err != ok) return err;
    var matched: u32 = 0;
    var seen: u32 = 0;
    while (seen < list_cap) : (seen += 1) {
        var entry = FwFsDirentValue{};
        var present: u8 = 0;
        err = fw_fs_dir_next(&cursor, &entry, &present);
        if (err != ok or present == 0) break;
        if (cstrEq(&entry.name, leaf)) matched += 1;
    }
    const closed = fw_fs_dir_close(&cursor);
    if (err != ok) return err;
    if (closed != ok) return closed;
    return if (matched == 1) ok else invalid_arg;
}

fn validateStage(_: ?*anyopaque, staged: ?*FwFsFile) Ra8Err {
    var actual: [staged_val.len]u8 = @splat(0);
    var got: u32 = 0;
    const err = fw_fs_read(staged, &actual, actual.len, &got);
    if (err != ok) return err;
    if (got != staged_val.len) return invalid_arg;
    for (actual, staged_val) |a, b| if (a != b) return invalid_arg;
    return ok;
}

fn publishStaged() Ra8Err {
    @memset(&txn_work_state, 0);
    var txn = FwFsTransaction{};
    var err = fw_fs_transaction_begin(&fs_state.transactions, published_val, fw_fs_txn_create_new, &txn, &txn_work_state, txn_work_state.len);
    if (err != ok) return err;
    var written: u32 = 0;
    err = fw_fs_transaction_write(&txn, &staged_val, staged_val.len, &written);
    if (err != ok or written != staged_val.len) {
        _ = fw_fs_transaction_abort(&txn);
        return if (err != ok) err else invalid_arg;
    }
    err = fw_fs_transaction_validate(&txn, validateStage, null);
    if (err != ok) {
        _ = fw_fs_transaction_abort(&txn);
        return err;
    }
    var published: u8 = 0;
    err = fw_fs_transaction_commit(&txn, &published);
    if (err != ok) {
        _ = fw_fs_transaction_abort(&txn);
        return err;
    }
    if (published == 0) return invalid_arg;
    var again = FwFsTransaction{};
    if (fw_fs_transaction_begin(&fs_state.transactions, published_val, fw_fs_txn_create_new, &again, &txn_work_state, txn_work_state.len) == ok) {
        _ = fw_fs_transaction_abort(&again);
        return invalid_arg;
    }
    var stat = FwFsStat{};
    err = fw_fs_stat(&fs_state.names, published_val, &stat);
    if (err != ok) return err;
    return if (stat.exists and stat.size_bytes == staged_val.len) ok else invalid_arg;
}

fn checkGuard() Ra8Err {
    var stat = FwFsStat{};
    return if (fw_fs_stat(&fs_state.names, escape, &stat) == access_denied) ok else invalid_arg;
}

fn unwind() Ra8Err {
    var err = fw_fs_unlink(&fs_state.names, file_val);
    if (err != ok) return err;
    err = fw_fs_unlink(&fs_state.names, published_val);
    if (err != ok) return err;
    err = ra8_io_vfs_unmount(mount_name_val);
    if (err != ok) return err;
    const m = mount_state orelse return invalid_arg;
    err = ra8_fs_unmount(m);
    mount_state = null;
    return err;
}

fn reportVerdict(label: [:0]const u8, err: Ra8Err, pass: *bool) void {
    printStr("vfs_port_demo: ");
    printStr(label);
    if (err == ok) {
        printStr(" PASS\r\n");
        return;
    }
    printStr(" FAIL\r\n");
    pass.* = false;
}

pub fn main() void {
    ra8_log_init();
    const bcfg = Ra8BoardBringupCfg{ .console_baud = console_baud_val };
    var bout = Ra8BoardBringupOut{};
    const bringup_err = board.bringup.run(@ptrCast(@alignCast(&bcfg)), @ptrCast(@alignCast(&bout)));
    _ = board.console_stream.open(&uart);
    _ = io.log.attach(&uart);
    printStr("vfs_port_demo: boot\r\n");
    if (bringup_err != ok) {
        printStr("vfs_port_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(uart_chan);
        while (true) {}
    }
    var pass = true;
    const bound = bindVolume();
    reportVerdict("bind", bound, &pass);
    if (bound == ok) {
        reportVerdict("caps", checkCaps(), &pass);
        reportVerdict("round-trip", roundTrip(), &pass);
        reportVerdict("listing", walkDir(), &pass);
        reportVerdict("transaction", publishStaged(), &pass);
        reportVerdict("path-guard", checkGuard(), &pass);
        reportVerdict("unwind", unwind(), &pass);
    }
    printStr(if (pass) "vfs_port_demo: ALL PASS\r\n" else "vfs_port_demo: ALL FAIL\r\n");
    _ = ra8_sci_flush(uart_chan);
    while (true) {}
}
