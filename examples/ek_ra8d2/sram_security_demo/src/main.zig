//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 SRAM security attribution (CPSCU) and RMPU HAL demo (HUM Ch 58.2).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const err_ok: u16 = core.err.ok;
const err_invalid_arg: u16 = 0x103;
const err_null_ptr: u16 = 0x504;

const demo_baud: u32 = 115200;
const demo_period_ms: u32 = 1000;

const SramBankCfg = extern struct {
    ecc_mode: u8 = 0,
    on_error: u8 = 0,
    enable_1bit_latch: bool = false,
    eccrgn: u8 = 0,
    zero_init: bool = false,
};

const SramSecurityCfg = extern struct {
    bank_ns: [4]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    _pad: [2]u8 = @splat(0),
    boundary_offset: [4]u32 = @splat(0),
};

const SramConfig = extern struct {
    banks: [4]SramBankCfg = @splat(.{}),
    security: SramSecurityCfg = .{},
    apply_security: bool = false,
};

const SramStatus = extern struct {
    raw_esr: u16 = 0,
    one_bit_mask: u8 = 0,
    two_bit_mask: u8 = 0,
    addr_1bit: [4]usize = @splat(0),
    addr_2bit: [4]usize = @splat(0),
};

comptime {
    if (@sizeOf(SramConfig) != 48) @compileError("SramConfig size mismatch");
    if (@sizeOf(SramStatus) != 36) @compileError("SramStatus size mismatch");
}

const DispatchCtx = struct {
    global_calls: u32 = 0,
    bank_calls: u32 = 0,
    last_bank: u8 = 0xFF,
    last_2bit: bool = false,
    last_addr: usize = 0,
};

var g_rmpu_window: [64]u8 align(16) = @splat(0);

fn onGlobalSramErr(ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) void {
    const st: *DispatchCtx = @ptrCast(@alignCast(ctx orelse return));
    st.global_calls += 1;
    st.last_bank = bank;
    st.last_2bit = is_2bit;
    st.last_addr = err_addr;
}

fn onBankSramErr(ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) void {
    const st: *DispatchCtx = @ptrCast(@alignCast(ctx orelse return));
    st.bank_calls += 1;
    st.last_bank = bank;
    st.last_2bit = is_2bit;
    st.last_addr = err_addr;
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: board.bringup.Cfg = .{
        .console_baud = demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bringup_cfg, &rates) != err_ok) panicHalt();
}

fn runSelfTest() bool {
    var cfg = SramConfig{
        .apply_security = true,
    };
    if (hal.abi.ra8_sram_init(&cfg) != err_ok) return false;

    if (hal.abi.ra8_sram_set_security(0x10) != err_invalid_arg) return false;
    if (hal.abi.ra8_sram_set_boundary(4, 0) != err_invalid_arg) return false;
    if (hal.abi.ra8_sram_set_boundary(0, 0x1000) != err_invalid_arg) return false;

    if (hal.abi.ra8_sram_set_security(0) != err_ok) return false;
    if (hal.abi.ra8_sram_set_ecc_security(false) != err_ok) return false;
    if (hal.abi.ra8_sram_set_boundary(2, 0) != err_ok) return false;

    if (hal.abi.ra8_sram_attach_handler(null, null) != err_null_ptr) return false;
    if (hal.abi.ra8_sram_attach_bank_handler(4, @ptrCast(&onBankSramErr), null) != err_invalid_arg) return false;

    var ctx: DispatchCtx = .{};
    if (hal.abi.ra8_sram_attach_handler(@ptrCast(&onGlobalSramErr), &ctx) != err_ok) return false;
    if (hal.abi.ra8_sram_attach_bank_handler(2, @ptrCast(&onBankSramErr), &ctx) != err_ok) return false;

    const sample_addr: usize = @intFromPtr(&g_rmpu_window);
    hal.abi.ra8_sram_dispatch(2, false, sample_addr);
    if (ctx.global_calls != 1 or ctx.bank_calls != 1) return false;
    if (ctx.last_bank != 2 or ctx.last_2bit or ctx.last_addr != sample_addr) return false;

    var esr_st = SramStatus{};
    const fired = hal.abi.ra8_sram_dispatch_from_esr(&esr_st);
    if (fired != 0 or esr_st.raw_esr != 0) return false;

    const start_addr: u32 = @truncate(@intFromPtr(&g_rmpu_window));
    const end_addr: u32 = start_addr + @as(u32, g_rmpu_window.len) - 1;
    if (hal.rmpu.configureRegionHw(.{
        .master = .dmac0,
        .region = 0,
        .start_addr = start_addr + 4,
        .end_addr = end_addr,
    }) != err_invalid_arg) return false;
    if (hal.rmpu.configureRegionHw(.{
        .master = .mipi_dsi,
        .region = 1,
        .start_addr = start_addr,
        .end_addr = end_addr,
    }) != err_invalid_arg) return false;
    if (hal.rmpu.configureRegionHw(.{
        .master = .dmac0,
        .region = 0,
        .start_addr = start_addr,
        .end_addr = end_addr,
        .allow_read = true,
        .allow_write = true,
        .enable = true,
    }) != err_ok) return false;
    hal.rmpu.setMasterEnabledHw(.dmac0, true);
    hal.rmpu.setMasterEnabledHw(.dmac0, false);

    return true;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    const ok = runSelfTest();
    while (true) {
        if (ok) {
            _ = board.console.write("sram_security: cpscu=ok dispatch=ok rmpu=ok PASS\r\n");
            _ = board.leds.toggle(board.leds.led1);
        } else {
            _ = board.console.write("sram_security: selftest FAIL\r\n");
            _ = board.leds.toggle(board.leds.led2);
        }
        core.time.delayMs(demo_period_ms);
    }
}
