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

const ra8_err_t = u16;
const ra8_fs_mount_t = opaque {};
const ra8_board_bringup_cfg_t = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_io_stream_t = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const ra8_io_blockdev_t = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const ra8_fs_backend_t = extern struct { raw: [20]u8 align(4) = @splat(0) };
const ra8_fs_format_opts_t = extern struct { type: u8 = 0, label: ?[*:0]const u8 = null, sectors_per_cluster: u8 = 0 };
const fw_fs_caps_t = extern struct {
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
const fw_fs_namespace_t = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null, caps: fw_fs_caps_t = .{} };
const fw_fs_t = extern struct { names: fw_fs_namespace_t = .{}, streams: fw_fs_namespace_t = .{}, transactions: fw_fs_namespace_t = .{}, caps: fw_fs_caps_t = .{} };
const fw_fs_ra8_vfs_state_t = extern struct { raw: [1092]u8 align(4) = @splat(0) };
const fw_fs_ra8_vfs_cfg_t = extern struct { mount_name: [*:0]const u8, mount: ?*ra8_fs_mount_t, removable_media: bool = false };
const fw_fs_file_t = extern struct { raw: [20]u8 align(4) = @splat(0) };
const fw_fs_dir_t = extern struct { raw: [64]u8 align(8) = @splat(0) };
const fw_fs_transaction_t = extern struct { raw: [20]u8 align(4) = @splat(0) };
const fw_fs_datetime_t = extern struct { nanosecond: u32 = 0, year: u16 = 0, utc_offset_min: i16 = 0, month: u8 = 0, day: u8 = 0, hour: u8 = 0, minute: u8 = 0, second: u8 = 0 };
const fw_fs_timestamp_t = extern struct { value: fw_fs_datetime_t = .{}, valid: bool = false, utc_offset_valid: bool = false };
const fw_fs_stat_t = extern struct { size_bytes: u64 = 0, created: fw_fs_timestamp_t = .{}, modified: fw_fs_timestamp_t = .{}, accessed: fw_fs_timestamp_t = .{}, type: u8 = 0, exists: bool = false };
const fw_fs_dirent_value_t = extern struct { name: [512]u8 = @splat(0), size_bytes: u64 = 0, name_bytes: u16 = 0, type: u8 = 0 };

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_console_stream(out: *ra8_io_stream_t) ra8_err_t {
    return board.console_stream.open(@ptrCast(@alignCast(out)));
}
inline fn ra8_io_log_attach(s: *ra8_io_stream_t) ra8_err_t {
    return io.abi.ra8_io_log_attach(@ptrCast(@alignCast(s)));
}
inline fn ra8_io_stream_puts(s: *ra8_io_stream_t, str: [*:0]const u8) ra8_err_t {
    return io.abi.ra8_io_stream_puts(@ptrCast(@alignCast(s)), str);
}
const ra8_sci_flush = hal.abi.ra8_sci_flush;
inline fn ra8_io_blockdev_ram_init(bd: *ra8_io_blockdev_t, state: [*]u8, storage: [*]u8, block_count: u32, read_only: bool) ra8_err_t {
    return io.abi.ra8_io_blockdev_ram_init(@ptrCast(@alignCast(bd)), @ptrCast(@alignCast(state)), storage, block_count, read_only);
}
inline fn ra8_io_blockdev_as_fs_backend(bd: *const ra8_io_blockdev_t, out: *ra8_fs_backend_t) ra8_err_t {
    return io.abi.ra8_io_blockdev_as_fs_backend(@ptrCast(@alignCast(bd)), out);
}
inline fn ra8_fs_format(backend: *const ra8_fs_backend_t, opts: *const ra8_fs_format_opts_t) ra8_err_t {
    return fs.abi.ra8_fs_format(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(opts)));
}
inline fn ra8_fs_mount(backend: *const ra8_fs_backend_t, out_handle: *?*ra8_fs_mount_t) ra8_err_t {
    return fs.abi.ra8_fs_mount(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(out_handle)));
}
const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
const ra8_io_vfs_init = io.abi.ra8_io_vfs_init;
const ra8_io_vfs_mount = io.abi.ra8_io_vfs_mount;
const ra8_io_vfs_unmount = io.abi.ra8_io_vfs_unmount;
extern fn fw_fs_ra8_vfs_init(out: *fw_fs_t, state: *fw_fs_ra8_vfs_state_t, cfg: *const fw_fs_ra8_vfs_cfg_t) callconv(.c) ra8_err_t;
extern fn fw_fs_get_caps(fs: *const fw_fs_t, out: *fw_fs_caps_t) callconv(.c) ra8_err_t;
extern fn fw_fs_mkdir(names: *const fw_fs_namespace_t, path: [*:0]const u8) callconv(.c) ra8_err_t;
extern fn fw_fs_stat(names: *const fw_fs_namespace_t, path: [*:0]const u8, out: *fw_fs_stat_t) callconv(.c) ra8_err_t;
extern fn fw_fs_unlink(names: *const fw_fs_namespace_t, path: [*:0]const u8) callconv(.c) ra8_err_t;
extern fn fw_fs_open(streams: *const fw_fs_namespace_t, path: [*:0]const u8, mode: u8, file: *fw_fs_file_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
extern fn fw_fs_read(file: *fw_fs_file_t, dst: [*]u8, cap: u32, out_read: *u32) callconv(.c) ra8_err_t;
extern fn fw_fs_write(file: *fw_fs_file_t, source: [*]const u8, length: u32, out_written: *u32) callconv(.c) ra8_err_t;
inline fn fw_fs_close(file: *fw_fs_file_t) ra8_err_t {
    return if_api.fs.abi.fw_fs_close(@ptrCast(@alignCast(file)));
}
extern fn fw_fs_dir_open(names: *const fw_fs_namespace_t, path: [*:0]const u8, directory: *fw_fs_dir_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
extern fn fw_fs_dir_next(directory: *fw_fs_dir_t, out: *fw_fs_dirent_value_t, out_entry: *bool) callconv(.c) ra8_err_t;
extern fn fw_fs_dir_close(directory: *fw_fs_dir_t) callconv(.c) ra8_err_t;
extern fn fw_fs_transaction_begin(port: *const fw_fs_namespace_t, destination: [*:0]const u8, policy: u8, transaction: *fw_fs_transaction_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
extern fn fw_fs_transaction_write(transaction: *fw_fs_transaction_t, source: [*]const u8, length: u32, out_written: *u32) callconv(.c) ra8_err_t;
extern fn fw_fs_transaction_validate(transaction: *fw_fs_transaction_t, validator: ?*const fn (?*anyopaque, *fw_fs_file_t) callconv(.c) ra8_err_t, validator_ctx: ?*anyopaque) callconv(.c) ra8_err_t;
extern fn fw_fs_transaction_commit(transaction: *fw_fs_transaction_t, out_published: *bool) callconv(.c) ra8_err_t;
extern fn fw_fs_transaction_abort(transaction: *fw_fs_transaction_t) callconv(.c) ra8_err_t;

const k_payload = [_]u8{ 0x52, 0x41, 0x38, 0x2D, 0x56, 0x46, 0x53 };
const k_staged = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
const k_dir: [*:0]const u8 = "/books";
const k_file: [*:0]const u8 = "/books/a.bin";
const k_leaf = "a.bin";
const k_published: [*:0]const u8 = "/books/staged.bin";
const k_escape: [*:0]const u8 = "/../escape";
const k_mount_name: [*:0]const u8 = "ram";

var s_disk: [k_disk_blocks * k_block_bytes]u8 = @splat(0);
var s_file_work: [k_file_work]u8 align(8) = @splat(0);
var s_dir_work: [k_dir_work]u8 align(8) = @splat(0);
var s_txn_work: [k_txn_work]u8 align(8) = @splat(0);
var s_blockdev: ra8_io_blockdev_t = .{};
var s_ram_state: [12]u8 align(4) = @splat(0);
var s_backend: ra8_fs_backend_t = .{};
var s_mount: ?*ra8_fs_mount_t = null;
var s_fs: fw_fs_t = .{};
var s_adapter: fw_fs_ra8_vfs_state_t = .{};
var s_uart: ra8_io_stream_t = .{};

comptime {
    if (@sizeOf(fw_fs_caps_t) != 40 or @sizeOf(fw_fs_namespace_t) != 48 or @sizeOf(fw_fs_t) != 184 or @sizeOf(fw_fs_stat_t) != 72 or @sizeOf(fw_fs_dirent_value_t) != 528) {
        @compileError("fw_fs ABI size mismatch");
    }
}

fn printStr(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn bindVolume() ra8_err_t {
    var err = ra8_io_blockdev_ram_init(&s_blockdev, &s_ram_state, &s_disk, k_disk_blocks, false);
    if (err != k_ra8_ok) return err;
    err = ra8_io_blockdev_as_fs_backend(&s_blockdev, &s_backend);
    if (err != k_ra8_ok) return err;
    const fmt = ra8_fs_format_opts_t{ .type = k_ra8_fs_type_fat12, .label = "PORT" };
    err = ra8_fs_format(&s_backend, &fmt);
    if (err != k_ra8_ok) return err;
    err = ra8_fs_mount(&s_backend, &s_mount);
    if (err != k_ra8_ok) return err;
    err = ra8_io_vfs_init();
    if (err != k_ra8_ok) return err;
    const m = s_mount orelse return k_ra8_err_invalid_arg;
    err = ra8_io_vfs_mount(k_mount_name, m);
    if (err != k_ra8_ok) return err;
    const cfg = fw_fs_ra8_vfs_cfg_t{ .mount_name = k_mount_name, .mount = m };
    return fw_fs_ra8_vfs_init(&s_fs, &s_adapter, &cfg);
}

fn isAligned(work: [*]const u8, alignment: u8) bool {
    if (alignment == 0) return true;
    return (@intFromPtr(work) % @as(usize, alignment)) == 0;
}

fn checkCaps() ra8_err_t {
    var caps = fw_fs_caps_t{};
    const err = fw_fs_get_caps(&s_fs, &caps);
    if (err != k_ra8_ok) return err;
    const required = k_fw_fs_cap_namespace | k_fw_fs_cap_stream | k_fw_fs_cap_transactions;
    const refused = k_fw_fs_cap_durable_file_sync | k_fw_fs_cap_durable_directory_sync | k_fw_fs_cap_atomic_replace | k_fw_fs_cap_symlinks;
    const honest = (caps.flags & required) == required and (caps.flags & refused) == 0;
    const fits = caps.file_workspace_bytes <= k_file_work and caps.transaction_workspace_bytes <= k_txn_work and caps.directory_workspace_bytes <= k_dir_work;
    const aligned = isAligned(&s_file_work, caps.file_workspace_align) and isAligned(&s_txn_work, caps.transaction_workspace_align) and isAligned(&s_dir_work, caps.directory_workspace_align);
    return if (honest and fits and aligned) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn roundTrip() ra8_err_t {
    @memset(&s_file_work, 0);
    var err = fw_fs_mkdir(&s_fs.names, k_dir);
    if (err != k_ra8_ok) return err;
    var file = fw_fs_file_t{};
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
    var stat = fw_fs_stat_t{};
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

fn walkDir() ra8_err_t {
    @memset(&s_dir_work, 0);
    var cursor = fw_fs_dir_t{};
    var err = fw_fs_dir_open(&s_fs.names, k_dir, &cursor, &s_dir_work, s_dir_work.len);
    if (err != k_ra8_ok) return err;
    var matched: u32 = 0;
    var seen: u32 = 0;
    while (seen < k_list_cap) : (seen += 1) {
        var entry = fw_fs_dirent_value_t{};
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

fn validateStage(_: ?*anyopaque, staged: *fw_fs_file_t) callconv(.c) ra8_err_t {
    var actual: [k_staged.len]u8 = @splat(0);
    var got: u32 = 0;
    const err = fw_fs_read(staged, &actual, actual.len, &got);
    if (err != k_ra8_ok) return err;
    if (got != k_staged.len) return k_ra8_err_invalid_arg;
    for (actual, k_staged) |a, b| if (a != b) return k_ra8_err_invalid_arg;
    return k_ra8_ok;
}

fn publishStaged() ra8_err_t {
    @memset(&s_txn_work, 0);
    var txn = fw_fs_transaction_t{};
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
    var again = fw_fs_transaction_t{};
    if (fw_fs_transaction_begin(&s_fs.transactions, k_published, k_fw_fs_txn_create_new, &again, &s_txn_work, s_txn_work.len) == k_ra8_ok) {
        _ = fw_fs_transaction_abort(&again);
        return k_ra8_err_invalid_arg;
    }
    var stat = fw_fs_stat_t{};
    err = fw_fs_stat(&s_fs.names, k_published, &stat);
    if (err != k_ra8_ok) return err;
    return if (stat.exists and stat.size_bytes == k_staged.len) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn checkGuard() ra8_err_t {
    var stat = fw_fs_stat_t{};
    return if (fw_fs_stat(&s_fs.names, k_escape, &stat) == k_ra8_err_access_denied) k_ra8_ok else k_ra8_err_invalid_arg;
}

fn unwind() ra8_err_t {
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

fn reportVerdict(label: [*:0]const u8, err: ra8_err_t, pass: *bool) void {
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
    const bcfg = ra8_board_bringup_cfg_t{ .console_baud = k_console_baud };
    var bout = ra8_board_bringup_out_t{};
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
