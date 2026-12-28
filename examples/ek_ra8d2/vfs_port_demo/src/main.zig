//! Portable fw_fs VFS adapter demo over RAM disk + FAT12.

const board = @import("ra8_board");
const core = @import("fw_core");
const io = @import("ra8_io");
const hal = @import("ra8_hal");
const fs = @import("fw_fs");
const if_api = @import("fw_if_api");

const k_uart_chan: u8 = 8;
const k_console_baud: u32 = 115200;
const k_disk_blocks: u32 = 512;
const k_block_bytes: usize = 512;
const k_file_work: usize = 64;
const k_txn_work: usize = 2048;
const k_dir_work: usize = 1024;
const k_list_cap: u32 = 8;
const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 259;
const k_ra8_err_access_denied: u16 = 274;
const k_ra8_fs_type_fat12: u8 = 12;
const k_fw_fs_node_file: u8 = 1;
const k_fw_fs_open_read: u8 = 0;
const k_fw_fs_open_write_truncate: u8 = 1;
const k_fw_fs_txn_create_new: u8 = 0;
const k_fw_fs_cap_namespace: u32 = 1;
const k_fw_fs_cap_stream: u32 = 2;
const k_fw_fs_cap_atomic_replace: u32 = 16;
const k_fw_fs_cap_durable_file_sync: u32 = 256;
const k_fw_fs_cap_durable_directory_sync: u32 = 512;
const k_fw_fs_cap_transactions: u32 = 1024;
const k_fw_fs_cap_symlinks: u32 = 2048;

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
extern fn fw_fs_ra8_vfs_init(out: *FwFs, state: *FwFsRa8VfsState, cfg: *const FwFsRa8VfsCfg) callconv(.c) Ra8Err;
extern fn fw_fs_get_caps(fs: *const FwFs, out: *FwFsCaps) callconv(.c) Ra8Err;
extern fn fw_fs_mkdir(names: *const FwFsNamespace, path: [*:0]const u8) callconv(.c) Ra8Err;
extern fn fw_fs_stat(names: *const FwFsNamespace, path: [*:0]const u8, out: *FwFsStat) callconv(.c) Ra8Err;
extern fn fw_fs_unlink(names: *const FwFsNamespace, path: [*:0]const u8) callconv(.c) Ra8Err;
extern fn fw_fs_open(streams: *const FwFsNamespace, path: [*:0]const u8, mode: u8, file: *FwFsFile, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) Ra8Err;
extern fn fw_fs_read(file: *FwFsFile, dst: [*]u8, cap: u32, out_read: *u32) callconv(.c) Ra8Err;
extern fn fw_fs_write(file: *FwFsFile, source: [*]const u8, length: u32, out_written: *u32) callconv(.c) Ra8Err;
inline fn fw_fs_close(file: *FwFsFile) Ra8Err {
    return if_api.fs.abi.fw_fs_close(@ptrCast(@alignCast(file)));
}
extern fn fw_fs_dir_open(names: *const FwFsNamespace, path: [*:0]const u8, directory: *FwFsDir, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) Ra8Err;
extern fn fw_fs_dir_next(directory: *FwFsDir, out: *FwFsDirentValue, out_entry: *bool) callconv(.c) Ra8Err;
extern fn fw_fs_dir_close(directory: *FwFsDir) callconv(.c) Ra8Err;
extern fn fw_fs_transaction_begin(port: *const FwFsNamespace, destination: [*:0]const u8, policy: u8, transaction: *FwFsTransaction, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) Ra8Err;
extern fn fw_fs_transaction_write(transaction: *FwFsTransaction, source: [*]const u8, length: u32, out_written: *u32) callconv(.c) Ra8Err;
extern fn fw_fs_transaction_validate(transaction: *FwFsTransaction, validator: ?*const fn (?*anyopaque, *FwFsFile) callconv(.c) Ra8Err, validator_ctx: ?*anyopaque) callconv(.c) Ra8Err;
extern fn fw_fs_transaction_commit(transaction: *FwFsTransaction, out_published: *bool) callconv(.c) Ra8Err;
extern fn fw_fs_transaction_abort(transaction: *FwFsTransaction) callconv(.c) Ra8Err;

const k_payload = [_]u8{ 0x52, 0x41, 0x38, 0x2D, 0x56, 0x46, 0x53 };
const k_staged = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
const k_dir = "/books";
const k_file = "/books/a.bin";
const k_leaf = "a.bin";
const k_published = "/books/staged.bin";
const k_escape = "/../escape";
const k_mount_name = "ram";

var s_disk: [k_disk_blocks * k_block_bytes]u8 = @splat(0);
var s_file_work: [k_file_work]u8 align(8) = @splat(0);
var s_dir_work: [k_dir_work]u8 align(8) = @splat(0);
var s_txn_work: [k_txn_work]u8 align(8) = @splat(0);
var s_blockdev: Ra8IoBlockdev = .{};
var s_ram_state: [12]u8 align(4) = @splat(0);
var s_backend: Ra8FsBackend = .{};
var s_mount: ?*Ra8FsMount = null;
var s_fs: FwFs = .{};
var s_adapter: FwFsRa8VfsState = .{};
var s_uart: Ra8IoStream = .{};

comptime {
    if (@sizeOf(FwFsCaps) != 40 or @sizeOf(FwFsNamespace) != 48 or @sizeOf(FwFs) != 184 or @sizeOf(FwFsStat) != 72 or @sizeOf(FwFsDirentValue) != 528) {
        @compileError("fw_fs ABI size mismatch");
    }
}

fn printStr(text: [:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn bindVolume() Ra8Err {
    var err = ra8_io_blockdev_ram_init(&s_blockdev, &s_ram_state, &s_disk, k_disk_blocks, false);
    if (err != k_ra8_ok) return err;
    err = ra8_io_blockdev_as_fs_backend(&s_blockdev, &s_backend);
    if (err != k_ra8_ok) return err;
    const fmt = Ra8FsFormatOpts{ .type = k_ra8_fs_type_fat12, .label = "PORT" };
    err = ra8_fs_format(&s_backend, &fmt);
    if (err != k_ra8_ok) return err;
    err = ra8_fs_mount(&s_backend, &s_mount);
    if (err != k_ra8_ok) return err;
    err = ra8_io_vfs_init();
    if (err != k_ra8_ok) return err;
    const m = s_mount orelse return k_ra8_err_invalid_arg;
    err = ra8_io_vfs_mount(k_mount_name, m);
    if (err != k_ra8_ok) return err;
    const cfg = FwFsRa8VfsCfg{ .mount_name = k_mount_name, .mount = m };
    return fw_fs_ra8_vfs_init(&s_fs, &s_adapter, &cfg);
}

fn isAligned(work: [*]const u8, alignment: u8) bool {
    if (alignment == 0) return true;
    return (@intFromPtr(work) % @as(usize, alignment)) == 0;
}

fn checkCaps() Ra8Err {
    var caps = FwFsCaps{};
    const err = fw_fs_get_caps(&s_fs, &caps);
    if (err != k_ra8_ok) return err;
    const required = k_fw_fs_cap_namespace | k_fw_fs_cap_stream | k_fw_fs_cap_transactions;
    const refused = k_fw_fs_cap_durable_file_sync | k_fw_fs_cap_durable_directory_sync | k_fw_fs_cap_atomic_replace | k_fw_fs_cap_symlinks;
    const honest = (caps.flags & required) == required and (caps.flags & refused) == 0;
    const fits = caps.file_workspace_bytes <= k_file_work and caps.transaction_workspace_bytes <= k_txn_work and caps.directory_workspace_bytes <= k_dir_work;
    const aligned = isAligned(&s_file_work, caps.file_workspace_align) and isAligned(&s_txn_work, caps.transaction_workspace_align) and isAligned(&s_dir_work, caps.directory_workspace_align);
    return if (honest and fits and aligned) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn roundTrip() Ra8Err {
    @memset(&s_file_work, 0);
    var err = fw_fs_mkdir(&s_fs.names, k_dir);
    if (err != k_ra8_ok) return err;
    var file = FwFsFile{};
    err = fw_fs_open(&s_fs.streams, k_file, k_fw_fs_open_write_truncate, &file, &s_file_work, s_file_work.len);
    if (err != k_ra8_ok) return err;
    var written: u32 = 0;
    err = fw_fs_write(&file, &k_payload, k_payload.len, &written);
    const closed = fw_fs_close(&file);
    if (err != k_ra8_ok) return err;
    if (closed != k_ra8_ok) return closed;
    if (written != k_payload.len) return k_ra8_err_invalid_arg;

    err = fw_fs_open(&s_fs.streams, k_file, k_fw_fs_open_read, &file, &s_file_work, s_file_work.len);
    if (err != k_ra8_ok) return err;
    var actual: [k_payload.len]u8 = @splat(0);
    var got: u32 = 0;
    err = fw_fs_read(&file, &actual, actual.len, &got);
    const reclosed = fw_fs_close(&file);
    if (err != k_ra8_ok) return err;
    if (reclosed != k_ra8_ok) return reclosed;
    if (got != k_payload.len) return k_ra8_err_invalid_arg;
    for (actual, k_payload) |a, b| if (a != b) return k_ra8_err_invalid_arg;
    var stat = FwFsStat{};
    err = fw_fs_stat(&s_fs.names, k_file, &stat);
    if (err != k_ra8_ok) return err;
    return if (stat.exists and stat.type == k_fw_fs_node_file and stat.size_bytes == k_payload.len) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn cstrEq(buf: []const u8, literal: []const u8) bool {
    var i: usize = 0;
    while (i < buf.len and buf[i] != 0) : (i += 1) {}
    if (i != literal.len) return false;
    for (buf[0..i], literal) |a, b| if (a != b) return false;
    return true;
}

fn walkDir() Ra8Err {
    @memset(&s_dir_work, 0);
    var cursor = FwFsDir{};
    var err = fw_fs_dir_open(&s_fs.names, k_dir, &cursor, &s_dir_work, s_dir_work.len);
    if (err != k_ra8_ok) return err;
    var matched: u32 = 0;
    var seen: u32 = 0;
    while (seen < k_list_cap) : (seen += 1) {
        var entry = FwFsDirentValue{};
        var present = false;
        err = fw_fs_dir_next(&cursor, &entry, &present);
        if (err != k_ra8_ok or !present) break;
        if (cstrEq(&entry.name, k_leaf)) matched += 1;
    }
    const closed = fw_fs_dir_close(&cursor);
    if (err != k_ra8_ok) return err;
    if (closed != k_ra8_ok) return closed;
    return if (matched == 1) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn validateStage(_: ?*anyopaque, staged: *FwFsFile) callconv(.c) Ra8Err {
    var actual: [k_staged.len]u8 = @splat(0);
    var got: u32 = 0;
    const err = fw_fs_read(staged, &actual, actual.len, &got);
    if (err != k_ra8_ok) return err;
    if (got != k_staged.len) return k_ra8_err_invalid_arg;
    for (actual, k_staged) |a, b| if (a != b) return k_ra8_err_invalid_arg;
    return k_ra8_ok;
}

fn publishStaged() Ra8Err {
    @memset(&s_txn_work, 0);
    var txn = FwFsTransaction{};
    var err = fw_fs_transaction_begin(&s_fs.transactions, k_published, k_fw_fs_txn_create_new, &txn, &s_txn_work, s_txn_work.len);
    if (err != k_ra8_ok) return err;
    var written: u32 = 0;
    err = fw_fs_transaction_write(&txn, &k_staged, k_staged.len, &written);
    if (err != k_ra8_ok or written != k_staged.len) {
        _ = fw_fs_transaction_abort(&txn);
        return if (err != k_ra8_ok) err else k_ra8_err_invalid_arg;
    }
    err = fw_fs_transaction_validate(&txn, validateStage, null);
    if (err != k_ra8_ok) {
        _ = fw_fs_transaction_abort(&txn);
        return err;
    }
    var published = false;
    err = fw_fs_transaction_commit(&txn, &published);
    if (err != k_ra8_ok) {
        _ = fw_fs_transaction_abort(&txn);
        return err;
    }
    if (!published) return k_ra8_err_invalid_arg;
    var again = FwFsTransaction{};
    if (fw_fs_transaction_begin(&s_fs.transactions, k_published, k_fw_fs_txn_create_new, &again, &s_txn_work, s_txn_work.len) == k_ra8_ok) {
        _ = fw_fs_transaction_abort(&again);
        return k_ra8_err_invalid_arg;
    }
    var stat = FwFsStat{};
    err = fw_fs_stat(&s_fs.names, k_published, &stat);
    if (err != k_ra8_ok) return err;
    return if (stat.exists and stat.size_bytes == k_staged.len) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn checkGuard() Ra8Err {
    var stat = FwFsStat{};
    return if (fw_fs_stat(&s_fs.names, k_escape, &stat) == k_ra8_err_access_denied) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn unwind() Ra8Err {
    var err = fw_fs_unlink(&s_fs.names, k_file);
    if (err != k_ra8_ok) return err;
    err = fw_fs_unlink(&s_fs.names, k_published);
    if (err != k_ra8_ok) return err;
    err = ra8_io_vfs_unmount(k_mount_name);
    if (err != k_ra8_ok) return err;
    const m = s_mount orelse return k_ra8_err_invalid_arg;
    err = ra8_fs_unmount(m);
    s_mount = null;
    return err;
}

fn reportVerdict(label: [:0]const u8, err: Ra8Err, pass: *bool) void {
    printStr("vfs_port_demo: ");
    printStr(label);
    if (err == k_ra8_ok) {
        printStr(" PASS\r\n");
        return;
    }
    printStr(" FAIL\r\n");
    pass.* = false;
}

pub fn main() void {
    ra8_log_init();
    const bcfg = Ra8BoardBringupCfg{ .console_baud = k_console_baud };
    var bout = Ra8BoardBringupOut{};
    const bringup_err = ra8_board_bringup(&bcfg, &bout);
    _ = ra8_board_console_stream(&s_uart);
    _ = ra8_io_log_attach(&s_uart);
    printStr("vfs_port_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        printStr("vfs_port_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(k_uart_chan);
        while (true) {}
    }
    var pass = true;
    const bound = bindVolume();
    reportVerdict("bind", bound, &pass);
    if (bound == k_ra8_ok) {
        reportVerdict("caps", checkCaps(), &pass);
        reportVerdict("round-trip", roundTrip(), &pass);
        reportVerdict("listing", walkDir(), &pass);
        reportVerdict("transaction", publishStaged(), &pass);
        reportVerdict("path-guard", checkGuard(), &pass);
        reportVerdict("unwind", unwind(), &pass);
    }
    printStr(if (pass) "vfs_port_demo: ALL PASS\r\n" else "vfs_port_demo: ALL FAIL\r\n");
    _ = ra8_sci_flush(k_uart_chan);
    while (true) {}
}
