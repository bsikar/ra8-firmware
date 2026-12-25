//! Drop-in block-device swap (RAM + xSPI), VFS streaming, and retargeted stdio demo.

const k_uart_chan: u8 = 8;
const k_uart_baud: u32 = 115200;
const k_pin_shift: u4 = 8;
const k_ram_blocks: u32 = 256;
const k_block_bytes: usize = 512;
const k_xspi_inst: u8 = 0;
const k_xspi_base: u32 = 0;
const k_xspi_blocks: u32 = 512;
const k_payload_len: u32 = 96;
const k_log_cap: u32 = 512;
const k_pat_mul: u32 = 7;
const k_pat_add: u32 = 3;
const k_pat_xor: u32 = 0x5A;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_size: u16 = 261;
const k_ra8_err_null_ptr: u16 = 1284;
const k_ra8_err_checksum_mismatch: u16 = 1282;
const k_ra8_xspi_lio_1s1s1s: u16 = 0;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_fs_mode_read: u8 = 0;
const k_ra8_fs_mode_write: u8 = 1;
const k_ra8_port_13: u16 = 13;
const k_ra8_pin_2: u16 = 2;
const k_ra8_pin_3: u16 = 3;
const k_ra8_psel_sci_async: u8 = 0x04;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_console: u8 = 3;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;

const ra8_err_t = u16;
const ra8_port_pin_t = u16;
const ra8_fs_mount_t = opaque {};
const ra8_fs_file_t = opaque {};
const fw_clock_t = opaque {};

const ra8_board_bringup_cfg_t = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const fw_clock_module_t = extern struct { kind: u8 = 0, index: u8 = 0 };
const ra8_sci_cfg_t = extern struct { baud: u32 = 0, data_bits: u8 = 0, parity: u8 = 0, stop_bits: u8 = 0, pclk_hz: u32 = 0 };
const ra8_io_blockdev_t = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const ra8_io_stream_t = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const ra8_io_stream_ram_state_t = extern struct { buf: ?[*]u8 = null, cap: u32 = 0, used: u32 = 0 };
const ra8_fs_backend_t = extern struct { raw: [20]u8 align(4) = @splat(0) };
const ra8_fs_format_opts_t = extern struct { type: u8 = 0, label: ?[*:0]const u8 = null, sectors_per_cluster: u8 = 0 };
const swap_backend_t = struct { bd: *ra8_io_blockdev_t, name: [*:0]const u8, label: [*:0]const u8, file: [*:0]const u8 };

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const fs = @import("fw_fs");
const if_api = @import("fw_if_api");

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
inline fn ra8_board_clock() *const fw_clock_t {
    return @ptrCast(board.clock.handle());
}
inline fn fw_clock_rate_for(clk: *const fw_clock_t, module: fw_clock_module_t, out_hz: *u32) ra8_err_t {
    return if_api.clock.rateFor(@ptrCast(@alignCast(clk)), .{ .kind = module.kind, .index = module.index }, out_hz);
}
const ra8_pfs_route_peripheral = hal.abi.ra8_pfs_route_peripheral;
inline fn ra8_sci_init(channel: u8, cfg: *const ra8_sci_cfg_t) ra8_err_t {
    return hal.abi.ra8_sci_init(channel, @ptrCast(cfg));
}
const ra8_sci_flush = hal.abi.ra8_sci_flush;
inline fn ra8_io_stream_uart_init(s: *ra8_io_stream_t, state: [*]u8, channel: u8) ra8_err_t {
    return io.abi.ra8_io_stream_uart_init(@ptrCast(s), @ptrCast(@alignCast(state)), channel);
}
inline fn ra8_io_stream_ram_init(s: *ra8_io_stream_t, state: *ra8_io_stream_ram_state_t, buf: [*]u8, cap: u32) ra8_err_t {
    return io.abi.ra8_io_stream_ram_init(@ptrCast(s), state, buf, cap);
}
inline fn ra8_io_stream_ram_used(state: *const ra8_io_stream_ram_state_t, out_used: *u32) ra8_err_t {
    return io.abi.ra8_io_stream_ram_used(state, out_used);
}
inline fn ra8_io_stream_puts(s: *ra8_io_stream_t, str: [*:0]const u8) ra8_err_t {
    return io.abi.ra8_io_stream_puts(@ptrCast(s), str);
}
inline fn ra8_io_stream_put_u32(s: *ra8_io_stream_t, value: u32) ra8_err_t {
    return io.abi.ra8_io_stream_put_u32(@ptrCast(s), value);
}
inline fn ra8_io_stream_write(s: *ra8_io_stream_t, buf: [*]const u8, len: u32, out_written: ?*u32) ra8_err_t {
    return io.abi.ra8_io_stream_write(s, buf, len, out_written);
}
inline fn ra8_io_log_attach(s: *ra8_io_stream_t) ra8_err_t {
    return io.abi.ra8_io_log_attach(@ptrCast(s));
}
inline fn ra8_io_blockdev_ram_init(bd: *ra8_io_blockdev_t, state: [*]u8, storage: [*]u8, block_count: u32, read_only: bool) ra8_err_t {
    return io.abi.ra8_io_blockdev_ram_init(@ptrCast(bd), @ptrCast(@alignCast(state)), storage, block_count, read_only);
}
inline fn ra8_xspi_init(instance: u8, mode: u16) ra8_err_t {
    return hal.abi.ra8_xspi_init(instance, @as(u32, mode));
}
inline fn ra8_io_blockdev_xspi_init(bd: *ra8_io_blockdev_t, state: [*]u8, instance: u8, base_off: u32, block_count: u32, read_only: bool) ra8_err_t {
    return io.abi.ra8_io_blockdev_xspi_init(@ptrCast(bd), state, instance, base_off, block_count, read_only);
}
inline fn ra8_io_blockdev_as_fs_backend(bd: *const ra8_io_blockdev_t, out: *ra8_fs_backend_t) ra8_err_t {
    return io.abi.ra8_io_blockdev_as_fs_backend(@ptrCast(bd), out);
}
inline fn ra8_fs_format(backend: *const ra8_fs_backend_t, opts: *const ra8_fs_format_opts_t) ra8_err_t {
    return fs.abi.ra8_fs_format(@ptrCast(backend), @ptrCast(opts));
}
inline fn ra8_fs_mount(backend: *const ra8_fs_backend_t, out_handle: *?*ra8_fs_mount_t) ra8_err_t {
    return fs.abi.ra8_fs_mount(@ptrCast(backend), @ptrCast(out_handle));
}
const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
const ra8_io_vfs_mount = io.abi.ra8_io_vfs_mount;
const ra8_io_vfs_unmount = io.abi.ra8_io_vfs_unmount;
inline fn ra8_io_vfs_open(path: [*:0]const u8, mode: u8, out_file: *?*ra8_fs_file_t) ra8_err_t {
    return io.abi.ra8_io_vfs_open(path, mode, @ptrCast(out_file));
}
inline fn ra8_fs_write(file: *ra8_fs_file_t, buf: [*]const u8, len: u32) ra8_err_t {
    return fs.abi.ra8_fs_write(@ptrCast(@alignCast(file)), buf, len);
}
inline fn ra8_fs_read(file: *ra8_fs_file_t, buf: [*]u8, max_len: u32, got_len: *u32) ra8_err_t {
    return fs.abi.ra8_fs_read(@ptrCast(@alignCast(file)), buf, max_len, got_len);
}
inline fn ra8_fs_close(file: *ra8_fs_file_t) ra8_err_t {
    return fs.abi.ra8_fs_close(@ptrCast(@alignCast(file)));
}

const s_swap_txd: ra8_port_pin_t = (k_ra8_port_13 << k_pin_shift) | k_ra8_pin_2;
const s_swap_rxd: ra8_port_pin_t = (k_ra8_port_13 << k_pin_shift) | k_ra8_pin_3;
var s_ram_disk: [k_ram_blocks * k_block_bytes]u8 = @splat(0);
var s_ram_bd: ra8_io_blockdev_t = .{};
var s_ram_state: [12]u8 align(4) = @splat(0);
var s_xspi_bd: ra8_io_blockdev_t = .{};
var s_xspi_state: [16]u8 align(4) = @splat(0);
var s_be: ra8_fs_backend_t = .{};
var s_uart: ra8_io_stream_t = .{};
var s_uart_state: [4]u8 align(4) = @splat(0);
var s_ram_log: ra8_io_stream_t = .{};
var s_ram_log_state: ra8_io_stream_ram_state_t = .{};
var s_ram_log_buf: [k_log_cap]u8 = @splat(0);
var s_payload: [k_payload_len]u8 = @splat(0);
var s_readback: [k_payload_len]u8 = @splat(0);

fn uartPrint(msg: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, msg);
}

fn fillPattern(len: u32) void {
    var i: u32 = 0;
    while (i < len) : (i += 1) s_payload[i] = @truncate(((i * k_pat_mul) + k_pat_add) ^ k_pat_xor);
}

fn vfsWrite(path: [*:0]const u8, len: u32) ra8_err_t {
    if (len > k_payload_len) return k_ra8_err_invalid_size;
    var wf: ?*ra8_fs_file_t = null;
    const oe = ra8_io_vfs_open(path, k_ra8_fs_mode_write, &wf);
    if (oe != k_ra8_ok) return oe;
    const f = wf orelse return k_ra8_err_null_ptr;
    const werr = ra8_fs_write(f, &s_payload, len);
    const cerr = ra8_fs_close(f);
    if (cerr != k_ra8_ok) return cerr;
    return werr;
}

fn vfsReadVerify(path: [*:0]const u8, len: u32) ra8_err_t {
    if (len > k_payload_len) return k_ra8_err_invalid_size;
    var rf: ?*ra8_fs_file_t = null;
    const oe = ra8_io_vfs_open(path, k_ra8_fs_mode_read, &rf);
    if (oe != k_ra8_ok) return oe;
    const f = rf orelse return k_ra8_err_null_ptr;
    @memset(&s_readback, 0);
    var got: u32 = 0;
    const rerr = ra8_fs_read(f, &s_readback, len, &got);
    const cerr = ra8_fs_close(f);
    if (cerr != k_ra8_ok) return cerr;
    if (rerr != k_ra8_ok) return rerr;
    if (got != len) return k_ra8_err_checksum_mismatch;
    for (s_payload[0..len], s_readback[0..len]) |a, b| {
        if (a != b) return k_ra8_err_checksum_mismatch;
    }
    return k_ra8_ok;
}

fn swapRunOne(b: *const swap_backend_t, len: u32, log: *ra8_io_stream_t) ra8_err_t {
    _ = ra8_io_stream_puts(log, "swap[");
    _ = ra8_io_stream_puts(log, b.name);
    _ = ra8_io_stream_puts(log, "]: mount ");
    _ = ra8_io_stream_puts(log, b.label);
    var e = ra8_io_blockdev_as_fs_backend(b.bd, &s_be);
    if (e != k_ra8_ok) return e;
    const opts = ra8_fs_format_opts_t{ .type = k_ra8_fs_type_fat12, .label = b.label };
    e = ra8_fs_format(&s_be, &opts);
    if (e != k_ra8_ok) return e;
    var mnt: ?*ra8_fs_mount_t = null;
    e = ra8_fs_mount(&s_be, &mnt);
    if (e != k_ra8_ok) return e;
    const mount_handle = mnt orelse return k_ra8_err_null_ptr;
    e = ra8_io_vfs_mount(b.name, mount_handle);
    if (e != k_ra8_ok) return e;
    fillPattern(len);
    e = vfsWrite(b.file, len);
    if (e != k_ra8_ok) return e;
    e = vfsReadVerify(b.file, len);
    if (e != k_ra8_ok) return e;
    e = ra8_io_vfs_unmount(b.name);
    if (e != k_ra8_ok) return e;
    e = ra8_fs_unmount(mount_handle);
    if (e != k_ra8_ok) return e;
    _ = ra8_io_stream_puts(log, " -> ");
    _ = ra8_io_stream_put_u32(log, len);
    _ = ra8_io_stream_puts(log, " bytes ok\r\n");
    return k_ra8_ok;
}

fn swapRunAll(out_failed: *?[*:0]const u8) ra8_err_t {
    out_failed.* = null;
    var e = ra8_io_blockdev_ram_init(&s_ram_bd, &s_ram_state, &s_ram_disk, k_ram_blocks, false);
    if (e != k_ra8_ok) return e;
    e = ra8_xspi_init(k_xspi_inst, k_ra8_xspi_lio_1s1s1s);
    if (e != k_ra8_ok) return e;
    e = ra8_io_blockdev_xspi_init(&s_xspi_bd, &s_xspi_state, k_xspi_inst, k_xspi_base, k_xspi_blocks, false);
    if (e != k_ra8_ok) return e;
    const table = [2]swap_backend_t{
        .{ .bd = &s_ram_bd, .name = "ram", .label = "RAIORAM", .file = "ram:/DATA.BIN" },
        .{ .bd = &s_xspi_bd, .name = "xs", .label = "RAIOXS", .file = "xs:/DATA.BIN" },
    };
    for (&table) |*row| {
        const res = swapRunOne(row, k_payload_len, &s_ram_log);
        if (res != k_ra8_ok) {
            out_failed.* = row.name;
            return res;
        }
    }
    return k_ra8_ok;
}

fn replayCapture(out_used: *u32) ra8_err_t {
    var used: u32 = 0;
    var e = ra8_io_stream_ram_used(&s_ram_log_state, &used);
    if (e != k_ra8_ok) return e;
    uartPrint("ra8_io_swap_demo: --- ram-captured stdio ---\r\n");
    e = ra8_io_stream_write(&s_uart, &s_ram_log_buf, used, null);
    if (e != k_ra8_ok) return e;
    uartPrint("ra8_io_swap_demo: --- end capture ---\r\n");
    out_used.* = used;
    return k_ra8_ok;
}

fn setupOrHalt() void {
    var pclka_hz: u32 = 0;
    const bcfg = ra8_board_bringup_cfg_t{};
    var bout = ra8_board_bringup_out_t{};
    const clk_sci = fw_clock_module_t{ .kind = k_fw_clock_module_uart, .index = k_ra8_board_clock_uart_console };
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok or
        fw_clock_rate_for(ra8_board_clock(), clk_sci, &pclka_hz) != k_ra8_ok or
        ra8_pfs_route_peripheral(s_swap_txd, k_ra8_psel_sci_async, "swap.txd") != k_ra8_ok or
        ra8_pfs_route_peripheral(s_swap_rxd, k_ra8_psel_sci_async, "swap.rxd") != k_ra8_ok)
    {
        while (true) {}
    }
    const scfg = ra8_sci_cfg_t{ .baud = k_uart_baud, .data_bits = k_ra8_sci_data_8, .parity = k_ra8_sci_parity_none, .stop_bits = k_ra8_sci_stop_1, .pclk_hz = pclka_hz };
    if (ra8_sci_init(k_uart_chan, &scfg) != k_ra8_ok) while (true) {};
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = ra8_io_stream_uart_init(&s_uart, &s_uart_state, k_uart_chan);
    _ = ra8_io_log_attach(&s_uart);
    uartPrint("ra8_io_swap_demo: boot\r\n");
    _ = ra8_io_stream_ram_init(&s_ram_log, &s_ram_log_state, &s_ram_log_buf, k_log_cap);
    var failed: ?[*:0]const u8 = null;
    const swap_e = swapRunAll(&failed);
    var captured: u32 = 0;
    const rep_e = replayCapture(&captured);
    if (swap_e == k_ra8_ok) {
        uartPrint("ra8_io_swap_demo: two-backend swap (ram + xs) PASS\r\n");
    } else if (failed) |name| {
        uartPrint("ra8_io_swap_demo: backend ");
        uartPrint(name);
        uartPrint(" FAIL\r\n");
    } else {
        uartPrint("ra8_io_swap_demo: swap FAIL\r\n");
    }
    if (rep_e == k_ra8_ok and captured > 0) {
        uartPrint("ra8_io_swap_demo: ram-stream capture ");
        _ = ra8_io_stream_put_u32(&s_uart, captured);
        uartPrint(" bytes PASS\r\n");
    } else {
        uartPrint("ra8_io_swap_demo: ram-stream capture FAIL\r\n");
    }
    _ = ra8_sci_flush(k_uart_chan);
    while (true) {}
}
