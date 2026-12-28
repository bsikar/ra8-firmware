// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Wear-levelled block I/O + power-cycle survival over the FTL.

const board = @import("ra8_board");
const core = @import("fw_core");
const if_api = @import("fw_if_api");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const ftl = @import("fw_ftl");

const k_ra8_flash_code_start: usize = 0x02000000;
const k_ra8_flash_code_size: usize = 0x00100000;
const k_ra8_io_mram_scratch_start: usize = 0x02080000;
const demo_mram_window_bytes: usize = 0x00004000;
const demo_mram_base: usize = (k_ra8_flash_code_start + k_ra8_flash_code_size) - demo_mram_window_bytes;

const demo_uart_chan: u8 = 8;
const demo_uart_baud: u32 = 115200;
const demo_total_blocks: usize = 24;
const demo_ftl_logical: usize = 8;
const demo_tail_blocks: usize = 1;
const demo_one_block: u32 = 1;
const demo_test_lbn: u32 = 2;
const demo_writes: u32 = 12;
const demo_block: usize = 512;
const demo_pin_shift: u4 = 8;
const demo_mrcfreq_mhz: u16 = 250;
const demo_mrefreq_mhz: u8 = 125;
const demo_seed_mul: u32 = 17;
const demo_lbn_mul: u32 = 5;
const demo_tag_base: u32 = 1;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 260;
const k_ra8_err_out_of_range: u16 = 520;
const k_ra8_err_checksum_mismatch: u16 = 1282;
const k_ra8_ftl_unmapped: u16 = 65535;
const k_ra8_ftl_mount_cold: u8 = 0;
const k_ra8_ftl_mount_resumed: u8 = 1;
const k_ra8_io_erase_value_ones: u8 = 255;

const fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_console: u8 = 3;
const k_ra8_psel_sci_async: u8 = 4;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;
const k_ra8_port_13: u16 = 13;
const k_ra8_pin_2: u16 = 2;
const k_ra8_pin_3: u16 = 3;
const demo_txd: u16 = (k_ra8_port_13 << demo_pin_shift) | k_ra8_pin_2;
const demo_rxd: u16 = (k_ra8_port_13 << demo_pin_shift) | k_ra8_pin_3;

comptime {
    if (demo_mram_base < k_ra8_io_mram_scratch_start) @compileError("scratch base too low");
    if ((demo_mram_base + demo_mram_window_bytes) > (k_ra8_flash_code_start + k_ra8_flash_code_size)) {
        @compileError("scratch exceeds Code MRAM");
    }
    if ((demo_total_blocks * demo_block) > demo_mram_window_bytes) {
        @compileError("FTL volume exceeds window");
    }
}

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const FwClockModule = extern struct {
    kind: u8 = 0,
    index: u8 = 0,
};

const SciCfg = extern struct {
    baud: u32 = 0,
    data_bits: u8 = 0,
    parity: u8 = 0,
    stop_bits: u8 = 0,
    pclk_hz: u32 = 0,
};

const FlashCfg = extern struct {
    mrcfreq_mhz: u16 = 0,
    mrefreq_mhz: u8 = 0,
    prefetch_en: bool = false,
    ecc_encoder_enable: bool = false,
    ecc_decoder_enable: bool = false,
};

const IoBlockdev = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const IoBlockdevMramState = extern struct {
    base: usize = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

const FtlPblock = extern struct {
    erase_count: u32 = 0,
    state: u8 = 0,
};

const Ftl = extern struct {
    raw: ?*const IoBlockdev = null,
    map: ?[*]u16 = null,
    pblocks: ?[*]FtlPblock = null,
    scratch: ?[*]u8 = null,
    checkpoint: ?[*]u8 = null,
    ck_bytes: u32 = 0,
    logical_blocks: u32 = 0,
    physical_blocks: u32 = 0,
    reserved_lba: u32 = 0,
    reserved_blocks: u32 = 0,
    erase_value: u8 = 0,
};

const FtlCfg = extern struct {
    raw: ?*const IoBlockdev = null,
    map: ?[*]u16 = null,
    pblocks: ?[*]FtlPblock = null,
    scratch: ?[*]u8 = null,
    checkpoint: ?[*]u8 = null,
    checkpoint_bytes: u32 = 0,
    logical_blocks: u32 = 0,
    reserved_tail_blocks: u32 = 0,
};

const IoStream = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const IoStreamUartState = extern struct {
    channel: u8 = 0,
};

extern const g_ra8_ls_etext: u8;
extern const g_ra8_ls_sdata: u8;
extern const g_ra8_ls_edata: u8;
extern const g_ra8_ls_sidata: u8;

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
const ra8_board_clock = board.clock.handle;
inline fn fw_clock_rate_for(tree: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) u16 {
    return if_api.clock.rateFor(@ptrCast(@alignCast(tree)), .{ .kind = mod.kind, .index = mod.index }, out_hz);
}
const ra8_pfs_route_peripheral = hal.abi.ra8_pfs_route_peripheral;
inline fn ra8_sci_init(channel: u8, cfg: *const SciCfg) u16 {
    return hal.abi.ra8_sci_init(channel, @ptrCast(@alignCast(cfg)));
}
const ra8_sci_flush = hal.abi.ra8_sci_flush;
const ra8_flash_init = hal.abi.ra8_flash_init;
const ra8_flash_set_window = hal.abi.ra8_flash_set_window;
inline fn ra8_io_blockdev_mram_init(bd: *IoBlockdev, state: *IoBlockdevMramState, base_addr: usize, block_count: u32, read_only: bool) u16 {
    return io.abi.ra8_io_blockdev_mram_init(@ptrCast(@alignCast(bd)), state, base_addr, block_count, read_only);
}
inline fn ra8_io_blockdev_read(bd: *const IoBlockdev, lba: u32, count: u32, buf: [*]u8) u16 {
    return io.abi.ra8_io_blockdev_read(@ptrCast(@alignCast(bd)), lba, count, buf);
}
inline fn ra8_io_blockdev_write(bd: *const IoBlockdev, lba: u32, count: u32, buf: [*]const u8) u16 {
    return io.abi.ra8_io_blockdev_write(@ptrCast(@alignCast(bd)), lba, count, buf);
}
inline fn ra8_io_blockdev_erase(bd: *const IoBlockdev, lba: u32, count: u32) u16 {
    return io.abi.ra8_io_blockdev_erase(@ptrCast(@alignCast(bd)), lba, count);
}
inline fn ra8_io_stream_uart_init(s: *IoStream, state: *IoStreamUartState, channel: u8) u16 {
    return io.abi.ra8_io_stream_uart_init(@ptrCast(@alignCast(s)), @ptrCast(@alignCast(state)), channel);
}
inline fn ra8_io_log_attach(s: *IoStream) u16 {
    return io.abi.ra8_io_log_attach(@ptrCast(@alignCast(s)));
}
inline fn ra8_io_stream_puts(s: *IoStream, str: [:0]const u8) u16 {
    return io.abi.ra8_io_stream_puts(@ptrCast(@alignCast(s)), str.ptr);
}
inline fn ra8_io_stream_put_u32(s: *IoStream, value: u32) u16 {
    return io.abi.ra8_io_stream_put_u32(@ptrCast(@alignCast(s)), value);
}

var bd_val: IoBlockdev = .{};
var mstate: IoBlockdevMramState = .{};
var ftl_val: Ftl = .{};
var present: IoBlockdev = .{};
var map_val: [demo_ftl_logical]u16 = @splat(0);
var pblocks_val: [demo_total_blocks - demo_tail_blocks]FtlPblock = @splat(.{});
var scratch_val: [demo_block]u8 = @splat(0);
var ckbuf: [demo_block]u8 = @splat(0);
var uart: IoStream = .{};
var ust: IoStreamUartState = .{};

const demo_ftl_cfg = FtlCfg{
    .raw = &bd_val,
    .map = &map_val,
    .pblocks = &pblocks_val,
    .scratch = &scratch_val,
    .checkpoint = &ckbuf,
    .checkpoint_bytes = @intCast(ckbuf.len),
    .logical_blocks = @intCast(demo_ftl_logical),
    .reserved_tail_blocks = @intCast(demo_tail_blocks),
};

fn demoPrint(msg: [:0]const u8) void {
    _ = ra8_io_stream_puts(&uart, msg);
}

fn demoReportMap(lbn: u32, phys: u16) void {
    demoPrint("ra8_ftl_demo: logical ");
    _ = ra8_io_stream_put_u32(&uart, lbn);
    demoPrint(" now at physical ");
    _ = ra8_io_stream_put_u32(&uart, phys);
    demoPrint("\r\n");
}

fn demoReportMount(state: u8) void {
    if (state == k_ra8_ftl_mount_resumed) {
        demoPrint("ra8_ftl_demo: mounted, checkpoint in the reserved tail resumed\r\n");
        return;
    }
    demoPrint("ra8_ftl_demo: mounted, reserved tail blank so the mapping cold-started\r\n");
}

fn demoSetupOrHalt() void {
    var pclka_hz: u32 = 0;
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    const clk_sci = FwClockModule{
        .kind = fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_console,
    };
    if ((ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) or
        (fw_clock_rate_for(ra8_board_clock(), clk_sci, &pclka_hz) != k_ra8_ok) or
        (ra8_pfs_route_peripheral(demo_txd, k_ra8_psel_sci_async, "demo.txd") != k_ra8_ok) or
        (ra8_pfs_route_peripheral(demo_rxd, k_ra8_psel_sci_async, "demo.rxd") != k_ra8_ok))
    {
        while (true) {}
    }
    const sci_cfg = SciCfg{
        .baud = demo_uart_baud,
        .data_bits = k_ra8_sci_data_8,
        .parity = k_ra8_sci_parity_none,
        .stop_bits = k_ra8_sci_stop_1,
        .pclk_hz = pclka_hz,
    };
    if (ra8_sci_init(demo_uart_chan, &sci_cfg) != k_ra8_ok) {
        while (true) {}
    }
}

fn demoOpen() u16 {
    const etext_addr = @intFromPtr(&g_ra8_ls_etext);
    const sdata_addr = @intFromPtr(&g_ra8_ls_sdata);
    const edata_addr = @intFromPtr(&g_ra8_ls_edata);
    if (edata_addr < sdata_addr) return k_ra8_err_invalid_state;
    const idata_end = @intFromPtr(&g_ra8_ls_sidata) + (edata_addr - sdata_addr);
    const image_end = @max(idata_end, etext_addr);
    if (demo_mram_base < image_end) return k_ra8_err_out_of_range;

    const fcfg = FlashCfg{
        .mrcfreq_mhz = demo_mrcfreq_mhz,
        .mrefreq_mhz = demo_mrefreq_mhz,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
    var err = ra8_flash_init(&fcfg);
    if (err != k_ra8_ok) return err;
    err = ra8_flash_set_window(demo_mram_base, demo_mram_base + demo_mram_window_bytes);
    if (err != k_ra8_ok) return err;
    err = ra8_io_blockdev_mram_init(&bd_val, &mstate, demo_mram_base, @intCast(demo_total_blocks), false);
    if (err != k_ra8_ok) return err;
    return ra8_io_blockdev_erase(&bd_val, 0, @intCast(demo_total_blocks));
}

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (x != y) return false;
    }
    return true;
}

fn demoWriteVerify(lbn: u32, tag: u32, out_phys: *u16) u16 {
    var blk: [demo_block]u8 = @splat(0);
    for (0..demo_block) |i| {
        blk[i] = @truncate((@as(u32, @intCast(i)) *% demo_seed_mul) +% (lbn *% demo_lbn_mul) +% tag);
    }
    var err = ra8_io_blockdev_write(&present, lbn, demo_one_block, &blk);
    if (err != k_ra8_ok) return err;
    var got: [demo_block]u8 = @splat(0);
    err = ra8_io_blockdev_read(&present, lbn, demo_one_block, &got);
    if (err != k_ra8_ok) return err;
    if (!bytesEqual(&got, &blk)) return k_ra8_err_checksum_mismatch;
    return ftl.fw_ftl_phys_of(@ptrCast(&ftl_val), lbn, out_phys);
}

fn demoWearPhase(migrations: *u32, last_phys: *u16) u16 {
    var state: u8 = k_ra8_ftl_mount_cold;
    var err = ftl.fw_ftl_mount(@ptrCast(&ftl_val), @ptrCast(&demo_ftl_cfg), &state);
    if (err != k_ra8_ok) return err;
    demoReportMount(state);
    err = ftl.fw_ftl_as_blockdev(@ptrCast(&ftl_val), @ptrCast(&present));
    if (err != k_ra8_ok) return err;

    var moves: u32 = 0;
    var prev: u16 = k_ra8_ftl_unmapped;
    for (0..demo_writes) |k| {
        var cur: u16 = 0;
        const e = demoWriteVerify(demo_test_lbn, demo_tag_base + @as(u32, @intCast(k)), &cur);
        if (e != k_ra8_ok) return e;
        demoReportMap(demo_test_lbn, cur);
        if (prev != k_ra8_ftl_unmapped and cur != prev) moves += 1;
        prev = cur;
    }
    migrations.* = moves;
    last_phys.* = prev;
    return k_ra8_ok;
}

fn demoReopenNaive() u16 {
    ftl_val = .{};
    map_val = @splat(0);
    pblocks_val = @splat(.{});
    present = .{};
    var err = ftl.fw_ftl_init(
        @ptrCast(@alignCast(&ftl_val)),
        @ptrCast(@alignCast(&bd_val)),
        &map_val,
        @intCast(demo_ftl_logical),
        @ptrCast(@alignCast(&pblocks_val)),
        @intCast(demo_total_blocks - demo_tail_blocks),
        &scratch_val,
    );
    if (err != k_ra8_ok) return err;
    err = ftl.fw_ftl_as_blockdev(@ptrCast(&ftl_val), @ptrCast(&present));
    if (err != k_ra8_ok) return err;
    var got: [demo_block]u8 = @splat(0);
    err = ra8_io_blockdev_read(&present, demo_test_lbn, demo_one_block, &got);
    if (err != k_ra8_ok) return err;
    for (got) |b| {
        if (b != k_ra8_io_erase_value_ones) return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn demoRestore(want_tag: u32, want_phys: u16) u16 {
    ftl_val = .{};
    map_val = @splat(0);
    pblocks_val = @splat(.{});
    present = .{};
    var state: u8 = k_ra8_ftl_mount_cold;
    var err = ftl.fw_ftl_mount(@ptrCast(&ftl_val), @ptrCast(&demo_ftl_cfg), &state);
    if (err != k_ra8_ok) return err;
    demoReportMount(state);
    if (state != k_ra8_ftl_mount_resumed) return k_ra8_err_invalid_state;
    err = ftl.fw_ftl_as_blockdev(@ptrCast(&ftl_val), @ptrCast(&present));
    if (err != k_ra8_ok) return err;

    var want: [demo_block]u8 = @splat(0);
    for (0..demo_block) |i| {
        want[i] = @truncate((@as(u32, @intCast(i)) *% demo_seed_mul) +% (demo_test_lbn *% demo_lbn_mul) +% want_tag);
    }
    var got: [demo_block]u8 = @splat(0);
    err = ra8_io_blockdev_read(&present, demo_test_lbn, demo_one_block, &got);
    if (err != k_ra8_ok) return err;
    if (!bytesEqual(&got, &want)) return k_ra8_err_checksum_mismatch;

    var phys: u16 = 0;
    err = ftl.fw_ftl_phys_of(@ptrCast(&ftl_val), demo_test_lbn, &phys);
    if (err != k_ra8_ok) return err;
    if (phys != want_phys) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn demoReportWear() void {
    var hi: u32 = 0;
    var lo: u32 = 0;
    if (ftl.fw_ftl_wear_stats(@ptrCast(&ftl_val), &hi, &lo) != k_ra8_ok) {
        demoPrint("ra8_ftl_demo: wear stats unavailable\r\n");
        return;
    }
    demoPrint("ra8_ftl_demo: wear erase-count max ");
    _ = ra8_io_stream_put_u32(&uart, hi);
    demoPrint(" min ");
    _ = ra8_io_stream_put_u32(&uart, lo);
    demoPrint("\r\n");
}

fn demoRun() u16 {
    var migrations: u32 = 0;
    var last_phys: u16 = 0;
    var err = demoWearPhase(&migrations, &last_phys);
    if (err != k_ra8_ok) return err;
    demoReportWear();
    if (migrations == 0) return k_ra8_err_invalid_state;
    err = ftl.fw_ftl_sync(@ptrCast(&ftl_val));
    if (err != k_ra8_ok) return err;
    err = demoReopenNaive();
    if (err != k_ra8_ok) return err;
    demoPrint("ra8_ftl_demo: naive re-open lost the mapping (reads erase value)\r\n");
    err = demoRestore(demo_tag_base + demo_writes - demo_one_block, last_phys);
    if (err != k_ra8_ok) return err;
    err = ftl.fw_ftl_unmount(@ptrCast(&ftl_val));
    if (err != k_ra8_ok) return err;
    demoPrint("ra8_ftl_demo: unmounted, medium left recoverable\r\n");
    return k_ra8_ok;
}

pub fn main() void {
    ra8_log_init();
    demoSetupOrHalt();
    _ = ra8_io_stream_uart_init(&uart, &ust, demo_uart_chan);
    _ = ra8_io_log_attach(&uart);
    demoPrint("ra8_ftl_demo: boot\r\n");

    var e = demoOpen();
    if (e == k_ra8_ok) e = demoRun();
    if (e == k_ra8_ok) {
        demoPrint("ra8_ftl_demo: wear-level + power-cycle-survive on Code MRAM PASS\r\n");
    } else {
        demoPrint("ra8_ftl_demo: FAIL\r\n");
    }
    _ = ra8_sci_flush(demo_uart_chan);
    while (true) {}
}
