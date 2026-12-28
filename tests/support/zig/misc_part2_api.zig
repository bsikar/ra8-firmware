//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for core, error/exception, fake-time,
//! fake-world, e-paper SPI bus, embedded fonts (EPUB/miniz), and face-select
//! (reflow/reflow_cache) tests in `misc_part2`.

const builtin = @import("builtin");
const common = @import("host_common_api");

// ---- Re-exports from host_common_api --------------------------------------
pub const Ra8Err = common.Ra8Err;
pub const ok = common.ok;
pub const fail = common.fail;
pub const no_mem = common.no_mem;
pub const invalid_arg = common.invalid_arg;
pub const invalid_state = common.invalid_state;
pub const invalid_size = common.invalid_size;
pub const not_found = common.not_found;
pub const not_supported = common.not_supported;
pub const timeout = common.timeout;
pub const busy = common.busy;
pub const no_data = common.no_data;
pub const would_block = common.would_block;
pub const exists = common.exists;
pub const empty = common.empty;
pub const cancelled = common.cancelled;
pub const not_initialized = common.not_initialized;
pub const estop = common.estop;
pub const not_empty = common.not_empty;
pub const access_denied = common.access_denied;

pub const hw_init_failed = common.hw_init_failed;
pub const hw_not_ready = common.hw_not_ready;
pub const hw_timeout = common.hw_timeout;
pub const hw_error = common.hw_error;
pub const gpio_conflict = common.gpio_conflict;
pub const gpio_invalid_port = common.gpio_invalid_port;
pub const gpio_invalid_pin = common.gpio_invalid_pin;
pub const out_of_range = common.out_of_range;
pub const hw_unmapped = common.hw_unmapped;

pub const comm_error = common.comm_error;
pub const spi_error = common.spi_error;
pub const uart_error = common.uart_error;
pub const i2c_error = common.i2c_error;
pub const crc_mismatch = common.crc_mismatch;
pub const protocol_error = common.protocol_error;
pub const nack = common.nack;
pub const conflict = common.conflict;
pub const retry_limit = common.retry_limit;

pub const validation_failed = common.validation_failed;
pub const checksum_mismatch = common.checksum_mismatch;
pub const range_check_failed = common.range_check_failed;
pub const null_ptr = common.null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const Ra8Mstp = common.Ra8Mstp;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

// ---- fw_core.err helpers ---------------------------------------------------
pub inline fn ra8_err_is_error(err: Ra8Err) bool {
    return err != ok;
}

// ---- fw_core error handler -------------------------------------------------
pub extern fn ra8_fatal_error(tag: ?[*:0]const u8, message: ?[*:0]const u8, err: u32) callconv(.c) noreturn;

// ---- fw_arch_armv8m exception record ---------------------------------------
pub const Ra8ExceptionFrame = extern struct {
    r0: u32 = 0,
    r1: u32 = 0,
    r2: u32 = 0,
    r3: u32 = 0,
    r12: u32 = 0,
    lr: u32 = 0,
    pc: u32 = 0,
    xpsr: u32 = 0,
};

pub const Ra8ExceptionDiagnostics = extern struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    bfar: u32 = 0,
    mmfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

pub const ra8_exc_magic_valid: u32 = 0xFA17_DEAD;

pub const Ra8ExceptionLast = extern struct {
    magic: u32 = 0,
    exc_number: u32 = 0,
    frame: Ra8ExceptionFrame = .{},
    diag: Ra8ExceptionDiagnostics = .{},
    frame_ptr: usize = 0,
    nmisr: u32 = 0,
};

pub extern var g_ra8_exception_last: Ra8ExceptionLast;

pub extern fn ra8_exception_capture_diagnostics(out: ?*Ra8ExceptionDiagnostics) callconv(.c) void;
pub extern fn ra8_exception_report(frame: ?*const Ra8ExceptionFrame, exc_number: u32) callconv(.c) noreturn;
pub extern fn ra8_exception_report_nmi(frame: ?*const Ra8ExceptionFrame, nmisr: u32) callconv(.c) noreturn;

// ---- fw_core.time / host fake time -----------------------------------------
pub extern fn ra8_time_ms() callconv(.c) u32;
pub const ra8_fake_time_reset = common.ra8_fake_time_reset;
pub const ra8_fake_time_advance_ms = common.ra8_fake_time_advance_ms;

// ---- Host fake world -------------------------------------------------------
pub const ra8_fake_world_max_regions = common.ra8_fake_world_max_regions;

pub const ra8_fake_world_reset = common.ra8_fake_world_reset;
pub const ra8_fake_world_mark_ns = common.ra8_fake_world_mark_ns;
pub const ra8_fake_world_mark_s = common.ra8_fake_world_mark_s;
pub const ra8_fake_world_check_ns_range = common.ra8_fake_world_check_ns_range;

// ---- SPI / ra8_io SPI bus --------------------------------------------------
pub const Ra8SpiMode = u8;
pub const ra8_spi_mode_0: Ra8SpiMode = 0;
pub const ra8_spi_mode_1: Ra8SpiMode = 1;
pub const ra8_spi_mode_2: Ra8SpiMode = 2;
pub const ra8_spi_mode_3: Ra8SpiMode = 3;

pub const Ra8SpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: Ra8SpiMode = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const Ra8SpiBusOps = extern struct {
    xfer8: ?*const fn (?*anyopaque, u8, ?[*]u8) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoSpiBus = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_spi_init(channel: u8, cfg: ?*const Ra8SpiCfg) callconv(.c) Ra8Err;
pub extern fn ra8_io_spi_bus_as_ops(bus: ?*const Ra8IoSpiBus, out: ?*Ra8SpiBusOps) callconv(.c) Ra8Err;

// ---- Ahem TTF fixture (tests/fixtures/ahem_fixture.zig) --------------------
extern const fixture_ahem: [1]u8;
pub extern const fixture_ahem_len: u32;

pub fn fixtureAhemPtr() [*]const u8 {
    return @ptrCast(&fixture_ahem);
}

pub fn fixtureAhemSlice() []const u8 {
    return fixtureAhemPtr()[0..fixture_ahem_len];
}

// ---- fw_epub ---------------------------------------------------------------

// ---- fw_reflow -------------------------------------------------------------
