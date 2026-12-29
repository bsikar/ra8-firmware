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
const ra8_fs_type_fat12: u8 = 12;
const fw_fs_node_file: u8 = 1;
const fw_fs_open_read: u8 = 0;
const fw_fs_open_write_truncate: u8 = 1;
const fw_fs_txn_create_new: u8 = 0;
const fw_fs_cap_namespace: u32 = 1;
const fw_fs_cap_stream: u32 = 2;
const fw_fs_cap_atomic_replace: u32 = 16;
const fw_fs_cap_durable_file_sync: u32 = 256;
const fw_fs_cap_durable_directory_sync: u32 = 512;
const fw_fs_cap_transactions: u32 = 1024;
const fw_fs_cap_symlinks: u32 = 2048;

const Ra8Err = u16;
const Ra8FsMount = opaque {};
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8IoStream = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const Ra8IoBlockdev = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const Ra8FsBackend = extern struct { raw: [20]u8 align(4) = @splat(0) };
const Ra8FsFormatOpts = extern struct { type: u8 = 0, label: ?[*:0]const u8 = null, sectors_per_cluster: u8 = 0 };
const FwFsCaps = extern struct {
    max_file_bytes: u64 = 0,
    flags: u32 = 0,
    file_workspace_bytes: u32 = 0,
    directory_workspace_bytes: u32 = 0,
    transaction_workspace_bytes: u32 = 0,
    path_max_bytes: u16 = 0,
    name_max_bytes: u16 = 0,
    max_open_files: u16 = 0,
    max_open_directories: u16 = 0,
    file_workspace_align: u8 = 0,
    directory_workspace_align: u8 = 0,
    transaction_workspace_align: u8 = 0,
};
const FwFsNamespace = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null, caps: FwFsCaps = .{} };
const FwFs = extern struct { names: FwFsNamespace = .{}, streams: FwFsNamespace = .{}, transactions: FwFsNamespace = .{}, caps: FwFsCaps = .{} };
const FwFsRa8VfsState = extern struct { raw: [1092]u8 align(4) = @splat(0) };
const FwFsRa8VfsCfg = extern struct { mount_name: [*:0]const u8, mount: ?*Ra8FsMount, removable_media: bool = false };
const FwFsFile = extern struct { raw: [20]u8 align(4) = @splat(0) };
const FwFsDir = extern struct { raw: [64]u8 align(8) = @splat(0) };
const FwFsTransaction = extern struct { raw: [20]u8 align(4) = @splat(0) };
const FwFsDatetime = extern struct { nanosecond: u32 = 0, year: u16 = 0, utc_offset_min: i16 = 0, month: u8 = 0, day: u8 = 0, hour: u8 = 0, minute: u8 = 0, second: u8 = 0 };
const FwFsTimestamp = extern struct { value: FwFsDatetime = .{}, valid: bool = false, utc_offset_valid: bool = false };
const FwFsStat = extern struct { size_bytes: u64 = 0, created: FwFsTimestamp = .{}, modified: FwFsTimestamp = .{}, accessed: FwFsTimestamp = .{}, type: u8 = 0, exists: bool = false };
const FwFsDirentValue = extern struct { name: [512]u8 = @splat(0), size_bytes: u64 = 0, name_bytes: u16 = 0, type: u8 = 0 };

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_console_stream(out: *Ra8IoStream) Ra8Err {
    return board.console_stream.open(@ptrCast(@alignCast(out)));
}
inline fn ra8_io_log_attach(s: *Ra8IoStream) Ra8Err {
    return io.abi.ra8_io_log_attach(@ptrCast(@alignCast(s)));
}
inline fn ra8_io_stream_puts(s: *Ra8IoStream, str: [:0]const u8) Ra8Err {
    return io.abi.ra8_io_stream_puts(@ptrCast(@alignCast(s)), str.ptr);
}
const ra8_sci_flush = hal.abi.ra8_sci_flush;
inline fn ra8_io_blockdev_ram_init(bd: *Ra8IoBlockdev, state: [*]u8, storage: [*]u8, block_count: u32, read_only: bool) Ra8Err {
    return io.abi.ra8_io_blockdev_ram_init(@ptrCast(@alignCast(bd)), @ptrCast(@alignCast(state)), storage, block_count, read_only);
}
inline fn ra8_io_blockdev_as_fs_backend(bd: *const Ra8IoBlockdev, out: *Ra8FsBackend) Ra8Err {
    return io.abi.ra8_io_blockdev_as_fs_backend(@ptrCast(@alignCast(bd)), out);
}
inline fn ra8_fs_format(backend: *const Ra8FsBackend, opts: *const Ra8FsFormatOpts) Ra8Err {
    return fs.abi.ra8_fs_format(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(opts)));
}
inline fn ra8_fs_mount(backend: *const Ra8FsBackend, out_handle: *?*Ra8FsMount) Ra8Err {
    return fs.abi.ra8_fs_mount(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(out_handle)));
}
const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
const ra8_io_vfs_init = io.abi.ra8_io_vfs_init;
const ra8_io_vfs_mount = io.abi.ra8_io_vfs_mount;
const ra8_io_vfs_unmount = io.abi.ra8_io_vfs_unmount;
inline fn fw_fs_ra8_vfs_init(out: *FwFs, state: *FwFsRa8VfsState, cfg: *const FwFsRa8VfsCfg) Ra8Err {
    return if_ra8_vfs.fw_fs_ra8_vfs_init(@ptrCast(@alignCast(out)), @ptrCast(@alignCast(state)), @ptrCast(@alignCast(cfg)));
}
inline fn fw_fs_get_caps(fs_obj: *const FwFs, out: *FwFsCaps) Ra8Err {
    return if_api.fs.abi.fw_fs_get_caps(@ptrCast(@alignCast(fs_obj)), @ptrCast(@alignCast(out)));
}
inline fn fw_fs_mkdir(names: *const FwFsNamespace, path: [*:0]const u8) Ra8Err {
    return if_api.fs.abi.fw_fs_mkdir(@ptrCast(@alignCast(names)), path);
}
inline fn fw_fs_stat(names: *const FwFsNamespace, path: [*:0]const u8, out: *FwFsStat) Ra8Err {
    return if_api.fs.abi.fw_fs_stat(@ptrCast(@alignCast(names)), path, @ptrCast(@alignCast(out)));
}
inline fn fw_fs_unlink(names: *const FwFsNamespace, path: [*:0]const u8) Ra8Err {
    return if_api.fs.abi.fw_fs_unlink(@ptrCast(@alignCast(names)), path);
}
inline fn fw_fs_open(streams: *const FwFsNamespace, path: [*:0]const u8, mode: u8, file: *FwFsFile, workspace: ?*anyopaque, workspace_size: u32) Ra8Err {
    return if_api.fs.abi.fw_fs_open(@ptrCast(@alignCast(streams)), path, mode, @ptrCast(@alignCast(file)), workspace, workspace_size);
}
inline fn fw_fs_read(file: *FwFsFile, dst: [*]u8, cap: u32, out_read: *u32) Ra8Err {
    return if_api.fs.abi.fw_fs_read(@ptrCast(@alignCast(file)), dst, cap, out_read);
}
inline fn fw_fs_write(file: *FwFsFile, source: [*]const u8, length: u32, out_written: *u32) Ra8Err {
    return if_api.fs.abi.fw_fs_write(@ptrCast(@alignCast(file)), source, length, out_written);
}
inline fn fw_fs_close(file: *FwFsFile) Ra8Err {
    return if_api.fs.abi.fw_fs_close(@ptrCast(@alignCast(file)));
}
inline fn fw_fs_dir_open(names: *const FwFsNamespace, path: [*:0]const u8, directory: *FwFsDir, workspace: ?*anyopaque, workspace_size: u32) Ra8Err {
    return if_api.fs.abi.fw_fs_dir_open(@ptrCast(@alignCast(names)), path, @ptrCast(@alignCast(directory)), workspace, workspace_size);
}
inline fn fw_fs_dir_next(directory: *FwFsDir, out: *FwFsDirentValue, out_entry: *bool) Ra8Err {
    return if_api.fs.abi.fw_fs_dir_next(@ptrCast(@alignCast(directory)), @ptrCast(@alignCast(out)), @ptrCast(out_entry));
}
inline fn fw_fs_dir_close(directory: *FwFsDir) Ra8Err {
    return if_api.fs.abi.fw_fs_dir_close(@ptrCast(@alignCast(directory)));
}
inline fn fw_fs_transaction_begin(port: *const FwFsNamespace, destination: [*:0]const u8, policy: u8, transaction: *FwFsTransaction, workspace: ?*anyopaque, workspace_size: u32) Ra8Err {
    return if_api.fs.abi.fw_fs_transaction_begin(@ptrCast(@alignCast(port)), destination, policy, @ptrCast(@alignCast(transaction)), workspace, workspace_size);
}
inline fn fw_fs_transaction_write(transaction: *FwFsTransaction, source: [*]const u8, length: u32, out_written: *u32) Ra8Err {
    return if_api.fs.abi.fw_fs_transaction_write(@ptrCast(@alignCast(transaction)), source, length, out_written);
}
inline fn fw_fs_transaction_validate(transaction: *FwFsTransaction, validator: ?*const fn (?*anyopaque, *FwFsFile) callconv(.c) Ra8Err, validator_ctx: ?*anyopaque) Ra8Err {
    return if_api.fs.abi.fw_fs_transaction_validate(@ptrCast(@alignCast(transaction)), @ptrCast(validator), validator_ctx);
}
inline fn fw_fs_transaction_commit(transaction: *FwFsTransaction, out_published: *bool) Ra8Err {
    return if_api.fs.abi.fw_fs_transaction_commit(@ptrCast(@alignCast(transaction)), @ptrCast(out_published));
}
inline fn fw_fs_transaction_abort(transaction: *FwFsTransaction) Ra8Err {
    return if_api.fs.abi.fw_fs_transaction_abort(@ptrCast(@alignCast(transaction)));
}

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
var blockdev: Ra8IoBlockdev = .{};
var ram_state: [12]u8 align(4) = @splat(0);
var backend_state: Ra8FsBackend = .{};
var mount_state: ?*Ra8FsMount = null;
var fs_state: FwFs = .{};
var adapter: FwFsRa8VfsState = .{};
var uart: Ra8IoStream = .{};

comptime {
    if (@sizeOf(FwFsCaps) != 40 or @sizeOf(FwFsNamespace) != 48 or @sizeOf(FwFs) != 184 or @sizeOf(FwFsStat) != 72 or @sizeOf(FwFsDirentValue) != 528) {
        @compileError("fw_fs ABI size mismatch");
    }
}

fn printStr(text: [:0]const u8) void {
    _ = ra8_io_stream_puts(&uart, text);
}

fn bindVolume() Ra8Err {
    var err = ra8_io_blockdev_ram_init(&blockdev, &ram_state, &disk, disk_blocks, false);
    if (err != ok) return err;
    err = ra8_io_blockdev_as_fs_backend(&blockdev, &backend_state);
    if (err != ok) return err;
    const fmt = Ra8FsFormatOpts{ .type = ra8_fs_type_fat12, .label = "PORT" };
    err = ra8_fs_format(&backend_state, &fmt);
    if (err != ok) return err;
    err = ra8_fs_mount(&backend_state, &mount_state);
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
    const required = fw_fs_cap_namespace | fw_fs_cap_stream | fw_fs_cap_transactions;
    const refused = fw_fs_cap_durable_file_sync | fw_fs_cap_durable_directory_sync | fw_fs_cap_atomic_replace | fw_fs_cap_symlinks;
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
    return if (stat.exists and stat.type == fw_fs_node_file and stat.size_bytes == payload.len) ok else invalid_arg;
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
        var present = false;
        err = fw_fs_dir_next(&cursor, &entry, &present);
        if (err != ok or !present) break;
        if (cstrEq(&entry.name, leaf)) matched += 1;
    }
    const closed = fw_fs_dir_close(&cursor);
    if (err != ok) return err;
    if (closed != ok) return closed;
    return if (matched == 1) ok else invalid_arg;
}

fn validateStage(_: ?*anyopaque, staged: *FwFsFile) callconv(.c) Ra8Err {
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
    var published = false;
    err = fw_fs_transaction_commit(&txn, &published);
    if (err != ok) {
        _ = fw_fs_transaction_abort(&txn);
        return err;
    }
    if (!published) return invalid_arg;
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
    const bringup_err = ra8_board_bringup(&bcfg, &bout);
    _ = ra8_board_console_stream(&uart);
    _ = ra8_io_log_attach(&uart);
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
