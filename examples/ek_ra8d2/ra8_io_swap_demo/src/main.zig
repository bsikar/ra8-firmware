//! Drop-in block-device swap (RAM + xSPI), VFS streaming, and retargeted stdio demo.

const uart_chan: u8 = 8;
const uart_baud: u32 = 115200;
const pin_shift: u4 = 8;
const ram_blocks: u32 = 256;
const block_bytes: usize = 512;
const xspi_inst: u8 = 0;
const xspi_base: u32 = 0;
const xspi_blocks: u32 = 512;
const payload_len: u32 = 96;
const log_cap: u32 = 512;
const pat_mul: u32 = 7;
const pat_add: u32 = 3;
const pat_xor: u32 = 0x5A;

const ok: u16 = 0;
const invalid_size: u16 = 261;
const null_ptr: u16 = 1284;
const checksum_mismatch: u16 = 1282;
const ra8_xspi_lio_1s1s1s: u16 = 0;
const ra8_fs_type_fat12 = fs.fs_type_fat12;
const ra8_fs_mode_read: u8 = 0;
const ra8_fs_mode_write: u8 = 1;
const ra8_port_13: u16 = 13;
const ra8_pin_2: u16 = 2;
const ra8_pin_3: u16 = 3;
const ra8_psel_sci_async: u8 = 0x04;
const fw_clock_module_uart: u8 = 2;
const ra8_board_clock_uart_console: u8 = 3;
const ra8_sci_data_8: u8 = 8;
const ra8_sci_parity_none: u8 = 0;
const ra8_sci_stop_1: u8 = 0;

const Ra8Err = u16;
const Ra8PortPin = u16;
const Ra8FsMount = fs.Mount;
const Ra8FsFile = anyopaque;
const FwClock = opaque {};

const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const FwClockModule = extern struct { kind: u8 = 0, index: u8 = 0 };
const Ra8SciCfg = extern struct { baud: u32 = 0, data_bits: u8 = 0, parity: u8 = 0, stop_bits: u8 = 0, pclk_hz: u32 = 0 };
const Ra8IoBlockdev = io.Blockdev;
const Ra8IoStream = io.Stream;
const Ra8IoStreamRamState = io.StreamRamState;
const Ra8FsBackend = fs.Backend;
const Ra8FsFormatOpts = fs.FormatOpts;
const SwapBackend = struct { bd: *Ra8IoBlockdev, name: [:0]const u8, label: [:0]const u8, file: [:0]const u8 };

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const fs = @import("fw_fs");
const if_api = @import("fw_if_api");

const ra8_log_init = core.log.init;
inline fn fw_clock_rate_for(clk: *const FwClock, module: FwClockModule, out_hz: *u32) Ra8Err {
    return if_api.clock.rateFor(@ptrCast(@alignCast(clk)), .{ .kind = module.kind, .index = module.index }, out_hz);
}
const ra8_pfs_route_peripheral = hal.gpio.pfsRoutePeripheral;
const ra8_sci_flush = hal.sci.flush;
const ra8_fs_unmount = fs.unmount;
const ra8_io_vfs_mount = io.vfs.mount;
const ra8_io_vfs_unmount = io.vfs.unmount;

const swap_txd: Ra8PortPin = (ra8_port_13 << pin_shift) | ra8_pin_2;
const swap_rxd: Ra8PortPin = (ra8_port_13 << pin_shift) | ra8_pin_3;
var ram_disk: [ram_blocks * block_bytes]u8 = @splat(0);
var ram_bd: Ra8IoBlockdev = .{};
var ram_state: io.BlockdevRamState = .{};
var xspi_bd: Ra8IoBlockdev = .{};
var xspi_state: io.BlockdevXspiState = .{};
var be: Ra8FsBackend = .{};
var uart: Ra8IoStream = .{};
var uart_state: io.StreamUartState = .{};
var ram_log: Ra8IoStream = .{};
var ram_log_state: Ra8IoStreamRamState = .{};
var ram_log_buf: [log_cap]u8 = @splat(0);
var payload: [payload_len]u8 = @splat(0);
var readback: [payload_len]u8 = @splat(0);

fn uartPrint(msg: [:0]const u8) void {
    _ = io.stream.puts(&uart, msg);
}

fn fillPattern(len: u32) void {
    var i: u32 = 0;
    while (i < len) : (i += 1) payload[i] = @truncate(((i * pat_mul) + pat_add) ^ pat_xor);
}

fn vfsWrite(path: [:0]const u8, len: u32) Ra8Err {
    if (len > payload_len) return invalid_size;
    var wf: ?*Ra8FsFile = null;
    const oe = io.vfs.open(path, ra8_fs_mode_write, &wf);
    if (oe != ok) return oe;
    const f = wf orelse return null_ptr;
    const werr = fs.write(@ptrCast(@alignCast(f)), payload[0..len]);
    const cerr = fs.close(@ptrCast(@alignCast(f)));
    if (cerr != ok) return cerr;
    return werr;
}

fn vfsReadVerify(path: [:0]const u8, len: u32) Ra8Err {
    if (len > payload_len) return invalid_size;
    var rf: ?*Ra8FsFile = null;
    const oe = io.vfs.open(path, ra8_fs_mode_read, &rf);
    if (oe != ok) return oe;
    const f = rf orelse return null_ptr;
    @memset(&readback, 0);
    var got: u32 = 0;
    const rerr = fs.read(@ptrCast(@alignCast(f)), readback[0..len], &got);
    const cerr = fs.close(@ptrCast(@alignCast(f)));
    if (cerr != ok) return cerr;
    if (rerr != ok) return rerr;
    if (got != len) return checksum_mismatch;
    for (payload[0..len], readback[0..len]) |a, b| {
        if (a != b) return checksum_mismatch;
    }
    return ok;
}

fn swapRunOne(b: *const SwapBackend, len: u32, log: *Ra8IoStream) Ra8Err {
    _ = io.stream.puts(log, "swap[");
    _ = io.stream.puts(log, b.name);
    _ = io.stream.puts(log, "]: mount ");
    _ = io.stream.puts(log, b.label);
    var e = io.blockdev.asFsBackend(b.bd, &be);
    if (e != ok) return e;
    const opts = Ra8FsFormatOpts{ .type = ra8_fs_type_fat12, .label = b.label };
    e = fs.format(&be, &opts);
    if (e != ok) return e;
    var mnt: ?*Ra8FsMount = null;
    e = fs.mount(&be, &mnt);
    if (e != ok) return e;
    const mount_handle = mnt orelse return null_ptr;
    e = ra8_io_vfs_mount(b.name, mount_handle);
    if (e != ok) return e;
    fillPattern(len);
    e = vfsWrite(b.file, len);
    if (e != ok) return e;
    e = vfsReadVerify(b.file, len);
    if (e != ok) return e;
    e = ra8_io_vfs_unmount(b.name);
    if (e != ok) return e;
    e = ra8_fs_unmount(mount_handle);
    if (e != ok) return e;
    _ = io.stream.puts(log, " -> ");
    _ = io.stream.putU32(log, len);
    _ = io.stream.puts(log, " bytes ok\r\n");
    return ok;
}

fn swapRunAll(out_failed: *?[:0]const u8) Ra8Err {
    out_failed.* = null;
    var e = io.blockdev_ram.init(&ram_bd, &ram_state, &ram_disk, ram_blocks, false);
    if (e != ok) return e;
    e = hal.ospi.init(xspi_inst, @as(u32, ra8_xspi_lio_1s1s1s));
    if (e != ok) return e;
    e = io.blockdev_xspi.init(&xspi_bd, &xspi_state, xspi_inst, xspi_base, xspi_blocks, false);
    if (e != ok) return e;
    const table = [2]SwapBackend{
        .{ .bd = &ram_bd, .name = "ram", .label = "RAIORAM", .file = "ram:/DATA.BIN" },
        .{ .bd = &xspi_bd, .name = "xs", .label = "RAIOXS", .file = "xs:/DATA.BIN" },
    };
    for (&table) |*row| {
        const res = swapRunOne(row, payload_len, &ram_log);
        if (res != ok) {
            out_failed.* = row.name;
            return res;
        }
    }
    return ok;
}

fn replayCapture(out_used: *u32) Ra8Err {
    var used: u32 = 0;
    var e = io.stream_ram.used(&ram_log_state, &used);
    if (e != ok) return e;
    uartPrint("ra8_io_swap_demo: --- ram-captured stdio ---\r\n");
    e = io.stream.write(&uart, &ram_log_buf, used, null);
    if (e != ok) return e;
    uartPrint("ra8_io_swap_demo: --- end capture ---\r\n");
    out_used.* = used;
    return ok;
}

fn setupOrHalt() void {
    var pclka_hz: u32 = 0;
    const bcfg = Ra8BoardBringupCfg{};
    var bout = Ra8BoardBringupOut{};
    const clk_sci = FwClockModule{ .kind = fw_clock_module_uart, .index = ra8_board_clock_uart_console };
    if (board.bringup.run(@ptrCast(&bcfg), @ptrCast(&bout)) != ok or
        fw_clock_rate_for(@ptrCast(board.clock.handle()), clk_sci, &pclka_hz) != ok or
        ra8_pfs_route_peripheral(swap_txd, ra8_psel_sci_async, "swap.txd") != ok or
        ra8_pfs_route_peripheral(swap_rxd, ra8_psel_sci_async, "swap.rxd") != ok)
    {
        while (true) {}
    }
    const scfg = Ra8SciCfg{ .baud = uart_baud, .data_bits = ra8_sci_data_8, .parity = ra8_sci_parity_none, .stop_bits = ra8_sci_stop_1, .pclk_hz = pclka_hz };
    if (hal.sci.init(uart_chan, @ptrCast(&scfg)) != ok) while (true) {};
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = io.stream_uart.init(&uart, &uart_state, uart_chan);
    _ = io.log.attach(&uart);
    uartPrint("ra8_io_swap_demo: boot\r\n");
    _ = io.stream_ram.init(&ram_log, &ram_log_state, &ram_log_buf, log_cap);
    var failed: ?[:0]const u8 = null;
    const swap_e = swapRunAll(&failed);
    var captured: u32 = 0;
    const rep_e = replayCapture(&captured);
    if (swap_e == ok) {
        uartPrint("ra8_io_swap_demo: two-backend swap (ram + xs) PASS\r\n");
    } else if (failed) |name| {
        uartPrint("ra8_io_swap_demo: backend ");
        uartPrint(name);
        uartPrint(" FAIL\r\n");
    } else {
        uartPrint("ra8_io_swap_demo: swap FAIL\r\n");
    }
    if (rep_e == ok and captured > 0) {
        uartPrint("ra8_io_swap_demo: ram-stream capture ");
        _ = io.stream.putU32(&uart, captured);
        uartPrint(" bytes PASS\r\n");
    } else {
        uartPrint("ra8_io_swap_demo: ram-stream capture FAIL\r\n");
    }
    _ = ra8_sci_flush(uart_chan);
    while (true) {}
}
