//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full-duplex ESP-Hosted-MCU SPI host transport:
//!   - Legacy EK-RA8D2 Pmod1 SCI2 Simple-SPI vtable (`spiOpen` / `spiClose` / `spiBind`)
//!   - Board-agnostic `SPI_B` (`SPI0` / `SPI1`) + configurable GPIO control pins
//!     (`cs`, `handshake`, `data_ready`, optional `reset`, optional `boot`) framed
//!     with canonical ESP-Hosted-MCU 12-byte headers and 16-bit checksums (`SpiHostTransport`).

const builtin = @import("builtin");
const std = @import("std");
const abi = @import("esp_hosted_types.zig");
const c6proto = @import("c6proto");
const ra8_regs = @import("ra8_regs");
const c6proto_opts = @import("c6proto_options");

pub const spi_frame = c6proto.spi_frame;

const spi_tag: [:0]const u8 = "eh_spi";
const cs_setup_us: u32 = 25;

comptime {
    std.debug.assert(abi.ra8_esp_hosted_spi_mode == abi.ra8_spi_mode_3);
    std.debug.assert(abi.MAX_TRANSPORT_BUFFER_SIZE == 1600);
}

var spi_bus: abi.Ra8IoSpiBus = .{};
var injected_bus: ?*const abi.Ra8IoSpiBus = null;
var pin_if_override: ?*const abi.Ra8PinInterface = null;
var open_channel: u8 = 0;
var is_open: bool = false;

fn activePinIf() *const abi.Ra8PinInterface {
    return pin_if_override orelse abi.defaultPinInterface();
}

fn activeBus() ?*const abi.Ra8IoSpiBus {
    if (injected_bus) |bus| return bus;
    return if (is_open) &spi_bus else null;
}

fn routeDataPins() abi.Ra8Err {
    var err = abi.ra8_pfs_route_peripheral(
        abi.ra8_board_pmod1_spi_sck,
        abi.ra8_psel_sci_async,
        spi_tag,
    );
    if (err != abi.ok) return err;
    err = abi.ra8_pfs_route_peripheral(
        abi.ra8_board_pmod1_spi_copi,
        abi.ra8_psel_sci_async,
        spi_tag,
    );
    if (err != abi.ok) return err;
    return abi.ra8_pfs_route_peripheral(
        abi.ra8_board_pmod1_spi_cipo,
        abi.ra8_psel_sci_async,
        spi_tag,
    );
}

fn releasePins() void {
    _ = abi.ra8_gpio_release(abi.ra8_board_pmod1_spi_sck);
    _ = abi.ra8_gpio_release(abi.ra8_board_pmod1_spi_copi);
    _ = abi.ra8_gpio_release(abi.ra8_board_pmod1_spi_cipo);
    const pif = activePinIf();
    if (pif.release) |rel| {
        _ = rel(pif.ctx, abi.ra8_esp_hosted_pin_chip_select);
    }
}

pub fn spiOpen(
    sci_channel: u8,
    pclk_hz: u32,
    sck_hz: u32,
) abi.Ra8Err {
    if (is_open) return abi.invalid_state;
    if (pclk_hz == 0 or sck_hz == 0 or sci_channel != abi.ra8_board_pmod1_sci_channel) {
        return abi.invalid_arg;
    }

    var err = routeDataPins();
    if (err == abi.ok) {
        const pif = activePinIf();
        if (pif.output_init) |init_fn| {
            err = init_fn(pif.ctx, abi.ra8_esp_hosted_pin_chip_select, abi.ra8_level_high);
        } else {
            err = abi.invalid_state;
        }
    }
    if (err != abi.ok) {
        releasePins();
        abi.ra8_log_emit_error_val(spi_tag, "pin setup failed", err);
        return err;
    }

    const cfg: abi.Ra8SciSpiCfg = .{
        .baud_hz = sck_hz,
        .pclk_hz = pclk_hz,
        .mode = abi.ra8_esp_hosted_spi_mode,
        .lsb_first = false,
    };
    err = abi.ra8_sci_spi_init(sci_channel, &cfg);
    if (err == abi.ok) {
        err = abi.ra8_io_spi_bus_bind_sci_spi(&spi_bus, sci_channel);
    }
    if (err != abi.ok) {
        _ = abi.ra8_sci_spi_deinit(sci_channel);
        releasePins();
        spi_bus = .{};
        abi.ra8_log_emit_error_val(spi_tag, "sci simple-spi open failed", err);
        return abi.spi_error;
    }

    open_channel = sci_channel;
    is_open = true;
    abi.ra8_log_emit_info_val(spi_tag, "bus open on sci channel", sci_channel);
    return abi.ok;
}

pub fn spiClose() abi.Ra8Err {
    if (!is_open) return abi.not_initialized;
    const err = abi.ra8_sci_spi_deinit(open_channel);
    releasePins();
    spi_bus = .{};
    is_open = false;
    return if (err == abi.ok) abi.ok else abi.spi_error;
}

pub fn spiIsOpen() bool {
    return is_open;
}

pub fn spiSetBus(bus: ?*const abi.Ra8IoSpiBus) void {
    injected_bus = bus;
}

pub fn spiSetPinInterface(iface: ?*const abi.Ra8PinInterface) void {
    pin_if_override = iface;
}

fn busInit() ?*anyopaque {
    if (activeBus() == null) {
        abi.ra8_log_emit_warn(spi_tag, "bus init before the port opened the channel");
        return null;
    }
    return &spi_bus;
}

fn busDeinitImpl(bus_handle: ?*anyopaque) abi.OsiError!void {
    if (bus_handle == null or bus_handle != @as(?*anyopaque, @ptrCast(&spi_bus))) {
        return error.InvalidArg;
    }
    try abi.osiFromRa8Err(spiClose());
}

fn busDeinit(bus_handle: ?*anyopaque) i32 {
    return abi.osiResult(busDeinitImpl(bus_handle));
}

fn csSetupDelay() void {
    const funcs = abi.g_h.funcs orelse return;
    const usleep_fn = funcs._h_usleep orelse return;
    _ = usleep_fn(cs_setup_us);
}

fn doBusTransferImpl(transfer_context: ?*anyopaque) abi.OsiError!void {
    const ctx_ptr = transfer_context orelse return error.InvalidArg;
    if (!std.mem.isAligned(@intFromPtr(ctx_ptr), @alignOf(abi.HostedTransportContext))) {
        return error.InvalidArg;
    }
    const ctx: *abi.HostedTransportContext = @ptrCast(@alignCast(ctx_ptr));
    if (ctx.tx_buf == null or ctx.rx_buf == null) return error.InvalidArg;
    if (ctx.tx_buf_size == 0 or ctx.tx_buf_size > abi.MAX_TRANSPORT_BUFFER_SIZE) {
        return error.InvalidArg;
    }
    const bus = activeBus() orelse return error.Failed;

    const pif = activePinIf();
    const write_fn = pif.write orelse return error.Failed;
    try abi.osiFromRa8Err(write_fn(pif.ctx, abi.ra8_esp_hosted_pin_chip_select, abi.ra8_level_low));
    csSetupDelay();
    const err = abi.ra8_io_spi_bus_write_read(bus, ctx.tx_buf, ctx.rx_buf, ctx.tx_buf_size, abi.ra8_spi_width_8);
    const cs_err = write_fn(pif.ctx, abi.ra8_esp_hosted_pin_chip_select, abi.ra8_level_high);
    if (err != abi.ok) {
        abi.ra8_log_emit_error_val(spi_tag, "frame transfer failed", err);
        return error.Failed;
    }
    try abi.osiFromRa8Err(cs_err);
}

fn doBusTransfer(transfer_context: ?*anyopaque) i32 {
    return abi.osiResult(doBusTransferImpl(transfer_context));
}

pub fn spiBind(out_opt: ?*abi.HostedOsiFuncs) abi.Ra8Err {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(spi_tag, "vtable must not be nullptr");
        return abi.null_ptr;
    };
    out._h_bus_init = busInit;
    out._h_bus_deinit = busDeinit;
    out._h_do_bus_transfer = doBusTransfer;
    return if (out._h_do_bus_transfer != null) abi.ok else abi.invalid_state;
}

// =============================================================================
// Board-Agnostic SPI_B + GPIO ESP-Hosted-MCU Host Transport (RA8FW-2697)
// =============================================================================

pub const TransportError = error{
    InvalidChannel,
    InvalidPin,
    DuplicatePin,
    InvalidConfig,
    InvalidFrameSize,
    PayloadTooLarge,
    NotInitialized,
    AlreadyInitialized,
    PinConfigFailed,
    SpiInitFailed,
    SpiTransferFailed,
    Timeout,
};

/// Default RA8 PFS PSEL code for SPI_B (SPI0 / SPI1) per HUM Ch 20.
pub const default_spi_b_psel: u8 = 0x06;

/// Encode a Renesas RA8 port/pin pair into the canonical `(port << 8) | pin` value.
pub fn encodePin(port: u8, pin: u8) u16 {
    return (@as(u16, port) << 8) | @as(u16, pin);
}

/// Validate that a `PortPin` code lies within RA8 port/pin bounds (`0..14`, `0..15`).
pub fn isValidPin(pin_code: u16) bool {
    const port_idx = (pin_code >> 8) & 0xFF;
    const pin_idx = pin_code & 0xFF;
    return port_idx <= abi.ra8_port_max and pin_idx <= abi.ra8_pin_max;
}

/// Board-injected GPIO pinout and polarity configuration for ESP-Hosted-MCU over `SPI_B`.
pub const PinConfig = struct {
    sck: u16,
    copi: u16,
    cipo: u16,
    cs: u16,
    handshake: u16,
    data_ready: u16,
    reset: ?u16 = null,
    boot: ?u16 = null,
    spi_psel: u8 = default_spi_b_psel,
    cs_active_low: bool = true,
    reset_active_low: bool = true,
    boot_active_low: bool = true,
    handshake_active_high: bool = true,
    data_ready_active_high: bool = true,

    pub fn validate(self: PinConfig) TransportError!void {
        const required = [_]u16{
            self.sck,
            self.copi,
            self.cipo,
            self.cs,
            self.handshake,
            self.data_ready,
        };
        var all: [8]u16 = @splat(0);
        var count: usize = 0;
        for (required) |p| {
            if (!isValidPin(p)) return error.InvalidPin;
            all[count] = p;
            count += 1;
        }
        if (self.reset) |p| {
            if (!isValidPin(p)) return error.InvalidPin;
            all[count] = p;
            count += 1;
        }
        if (self.boot) |p| {
            if (!isValidPin(p)) return error.InvalidPin;
            all[count] = p;
            count += 1;
        }
        for (0..count) |i| {
            for (i + 1..count) |j| {
                if (all[i] == all[j]) return error.DuplicatePin;
            }
        }
    }

    pub fn csLevel(self: PinConfig, asserted: bool) u8 {
        const high = if (self.cs_active_low) !asserted else asserted;
        return if (high) abi.ra8_level_high else abi.ra8_level_low;
    }

    pub fn resetLevel(self: PinConfig, reset_active: bool) u8 {
        const high = if (self.reset_active_low) !reset_active else reset_active;
        return if (high) abi.ra8_level_high else abi.ra8_level_low;
    }

    pub fn bootLevel(self: PinConfig, boot_active: bool) u8 {
        const high = if (self.boot_active_low) !boot_active else boot_active;
        return if (high) abi.ra8_level_high else abi.ra8_level_low;
    }
};

/// Board-agnostic `ra8_spi_b` controller and GPIO configuration.
pub const SpiBConfig = struct {
    /// RA8 `SPI_B` hardware channel (`0` = SPI0, `1` = SPI1).
    channel: u8,
    baud_hz: u32 = 10_000_000,
    pclka_hz: u32 = 125_000_000,
    /// ESP-Hosted-MCU SPI mode (default Mode 3: CPOL=1, CPHA=1).
    mode: u8 = abi.ra8_esp_hosted_spi_mode,
    lsb_first: bool = false,
    loopback: bool = false,
    pins: PinConfig,
    /// Busy-wait spin iterations after asserting CS before clocking SPI frames.
    cs_setup_spins: u32 = 64,

    pub fn validate(self: SpiBConfig) TransportError!void {
        if (self.channel >= ra8_regs.spi.ra8_spi_b_channel_count) return error.InvalidChannel;
        if (self.baud_hz == 0 or self.pclka_hz == 0 or self.mode > 3) return error.InvalidConfig;
        try self.pins.validate();
    }
};

/// Zero-heap bus vtable consumed by `SpiHostTransport` and `SpiSocketBridge`.
pub const BusHal = struct {
    ctx: ?*anyopaque = null,
    readHandshake: *const fn (ctx: ?*anyopaque) bool,
    readDataReady: *const fn (ctx: ?*anyopaque) bool,
    setCs: *const fn (ctx: ?*anyopaque, asserted: bool) void,
    setReset: *const fn (ctx: ?*anyopaque, reset_active: bool) void = &noopSetBool,
    setBoot: *const fn (ctx: ?*anyopaque, boot_active: bool) void = &noopSetBool,
    transfer: *const fn (ctx: ?*anyopaque, tx: []const u8, rx: []u8) TransportError!void,
    delayMs: ?*const fn (ctx: ?*anyopaque, ms: u16) void = null,

    fn noopSetBool(_: ?*anyopaque, _: bool) void {}
};

const Ra8SpiCfgAbi = extern struct {
    baud_hz: u32,
    pclka_hz: u32,
    mode: u8,
    lsb_first: bool,
    loopback: bool,
};

/// Concrete RA8 `SPI_B` + `GPIO` HAL implementing `BusHal` for any valid board pinout.
/// Uses `ra8_hal.abi` when built in the workspace platform (`has_platform`), or
/// `ra8_regs` directly on standalone `thumb-freestanding` targets.
pub const Ra8SpiBHal = struct {
    cfg: SpiBConfig,
    initialized: bool = false,

    const poll_limit: u32 = 200_000;
    const owner_tag: [:0]const u8 = "c6_spi_b";

    pub fn init(cfg: SpiBConfig) TransportError!Ra8SpiBHal {
        try cfg.validate();
        return .{ .cfg = cfg, .initialized = false };
    }

    pub fn open(self: *Ra8SpiBHal) TransportError!void {
        if (self.initialized) return error.AlreadyInitialized;
        try self.cfg.validate();

        if (comptime c6proto_opts.has_platform) {
            const hal = @import("ra8_hal").abi;
            if (hal.ra8_pfs_route_peripheral(self.cfg.pins.sck, self.cfg.pins.spi_psel, owner_tag.ptr) != abi.ok) {
                return error.PinConfigFailed;
            }
            errdefer _ = hal.ra8_gpio_release(self.cfg.pins.sck);

            if (hal.ra8_pfs_route_peripheral(self.cfg.pins.copi, self.cfg.pins.spi_psel, owner_tag.ptr) != abi.ok) {
                return error.PinConfigFailed;
            }
            errdefer _ = hal.ra8_gpio_release(self.cfg.pins.copi);

            if (hal.ra8_pfs_route_peripheral(self.cfg.pins.cipo, self.cfg.pins.spi_psel, owner_tag.ptr) != abi.ok) {
                return error.PinConfigFailed;
            }
            errdefer _ = hal.ra8_gpio_release(self.cfg.pins.cipo);

            if (hal.ra8_gpio_output_init(self.cfg.pins.cs, self.cfg.pins.csLevel(false)) != abi.ok) {
                return error.PinConfigFailed;
            }
            errdefer _ = hal.ra8_gpio_release(self.cfg.pins.cs);

            if (hal.ra8_gpio_input_init(self.cfg.pins.handshake, abi.ra8_pull_none) != abi.ok) {
                return error.PinConfigFailed;
            }
            errdefer _ = hal.ra8_gpio_release(self.cfg.pins.handshake);

            if (hal.ra8_gpio_input_init(self.cfg.pins.data_ready, abi.ra8_pull_none) != abi.ok) {
                return error.PinConfigFailed;
            }
            errdefer _ = hal.ra8_gpio_release(self.cfg.pins.data_ready);

            if (self.cfg.pins.reset) |pin| {
                if (hal.ra8_gpio_output_init(pin, self.cfg.pins.resetLevel(false)) != abi.ok) {
                    return error.PinConfigFailed;
                }
            }
            errdefer if (self.cfg.pins.reset) |pin| {
                _ = hal.ra8_gpio_release(pin);
            };

            if (self.cfg.pins.boot) |pin| {
                if (hal.ra8_gpio_output_init(pin, self.cfg.pins.bootLevel(false)) != abi.ok) {
                    return error.PinConfigFailed;
                }
            }
            errdefer if (self.cfg.pins.boot) |pin| {
                _ = hal.ra8_gpio_release(pin);
            };

            const spi_cfg: Ra8SpiCfgAbi = .{
                .baud_hz = self.cfg.baud_hz,
                .pclka_hz = self.cfg.pclka_hz,
                .mode = self.cfg.mode,
                .lsb_first = self.cfg.lsb_first,
                .loopback = self.cfg.loopback,
            };
            if (hal.ra8_spi_init(self.cfg.channel, @ptrCast(&spi_cfg)) != abi.ok) {
                return error.SpiInitFailed;
            }
        } else if (comptime builtin.os.tag == .freestanding) {
            self.openDirectRegs();
        }

        self.initialized = true;
    }

    pub fn close(self: *Ra8SpiBHal) void {
        if (!self.initialized) return;
        if (comptime c6proto_opts.has_platform) {
            const hal = @import("ra8_hal").abi;
            _ = hal.ra8_spi_deinit(self.cfg.channel);
            _ = hal.ra8_gpio_release(self.cfg.pins.sck);
            _ = hal.ra8_gpio_release(self.cfg.pins.copi);
            _ = hal.ra8_gpio_release(self.cfg.pins.cipo);
            _ = hal.ra8_gpio_release(self.cfg.pins.cs);
            _ = hal.ra8_gpio_release(self.cfg.pins.handshake);
            _ = hal.ra8_gpio_release(self.cfg.pins.data_ready);
            if (self.cfg.pins.reset) |pin| _ = hal.ra8_gpio_release(pin);
            if (self.cfg.pins.boot) |pin| _ = hal.ra8_gpio_release(pin);
        } else if (comptime builtin.os.tag == .freestanding) {
            if (ra8_regs.spi.ra8_spi(self.cfg.channel)) |regs| {
                regs.SPCR = 0;
            }
        }
        self.initialized = false;
    }

    fn openDirectRegs(self: *const Ra8SpiBHal) void {
        // Un-gate SPI0 (MSTPB19) or SPI1 (MSTPB18)
        const mstp = ra8_regs.mstp.ra8_mstp();
        const mstp_bit: u5 = if (self.cfg.channel == 0) 19 else 18;
        mstp.MSTPCRB &= ~(@as(u32, 1) << mstp_bit);

        // Route SCK/COPI/CIPO via PFS and initialize GPIO control pins
        routePinDirect(self.cfg.pins.sck, self.cfg.pins.spi_psel);
        routePinDirect(self.cfg.pins.copi, self.cfg.pins.spi_psel);
        routePinDirect(self.cfg.pins.cipo, self.cfg.pins.spi_psel);
        initOutputPinDirect(self.cfg.pins.cs, self.cfg.pins.csLevel(false));
        initInputPinDirect(self.cfg.pins.handshake);
        initInputPinDirect(self.cfg.pins.data_ready);
        if (self.cfg.pins.reset) |pin| initOutputPinDirect(pin, self.cfg.pins.resetLevel(false));
        if (self.cfg.pins.boot) |pin| initOutputPinDirect(pin, self.cfg.pins.bootLevel(false));

        if (ra8_regs.spi.ra8_spi(self.cfg.channel)) |regs| {
            regs.SPCR = 0;
            regs.SPSRC = ra8_regs.spi.ra8_spsrc_mask_all;
            const spbr = computeSpbr(self.cfg.baud_hz, self.cfg.pclka_hz);
            regs.SPCR3 = @as(u32, spbr) << ra8_regs.spi.ra8_spcr3_bit_spbr;
            regs.SPDECR = 0;
            regs.SPCR2 = if (self.cfg.loopback) ra8_regs.spi.ra8_spcr2_mask_splp2 else 0;
            var spcmd: u32 = @as(u32, ra8_regs.spi.ra8_spcmd_spb_8bit) << ra8_regs.spi.ra8_spcmd_bit_spb_lo;
            if (self.cfg.mode == 1 or self.cfg.mode == 3) spcmd |= ra8_regs.spi.ra8_spcmd_mask_cpha;
            if (self.cfg.mode == 2 or self.cfg.mode == 3) spcmd |= ra8_regs.spi.ra8_spcmd_mask_cpol;
            if (self.cfg.lsb_first) spcmd |= ra8_regs.spi.ra8_spcmd_mask_lsbf;
            regs.SPCMD[0] = spcmd;
            regs.SPDCR = 0;
            regs.SPDCR2 = 0;
            regs.SPFCR = ra8_regs.spi.ra8_spfcr_mask_spfrst;
            regs.SPSRC = ra8_regs.spi.ra8_spsrc_mask_all;
            regs.SPCR = ra8_regs.spi.ra8_spcr_mask_mstr |
                ra8_regs.spi.ra8_spcr_mask_sckase |
                ra8_regs.spi.ra8_spcr_mask_spe;
        }
    }

    fn computeSpbr(baud_hz: u32, pclka_hz: u32) u8 {
        if (baud_hz == 0) return ra8_regs.spi.ra8_spbr_max;
        const denom: u64 = @as(u64, baud_hz) * 2;
        const q: u64 = (@as(u64, pclka_hz) + denom - 1) / denom;
        if (q <= 1) return 0;
        const div = q - 1;
        return if (div > ra8_regs.spi.ra8_spbr_max) ra8_regs.spi.ra8_spbr_max else @intCast(div);
    }

    fn routePinDirect(pin_code: u16, psel: u8) void {
        const port_idx: u8 = @intCast((pin_code >> 8) & 0xFF);
        const pin_idx: u8 = @intCast(pin_code & 0xFF);
        if (ra8_regs.pfs.ra8_pfs_pmn(port_idx, pin_idx)) |pfs_reg| {
            ra8_regs.pfs.ra8_pfs_pwpr_unlock();
            pfs_reg.* = (@as(u32, psel & 0x1F) << ra8_regs.pfs.ra8_pfs_bit_psel0);
            pfs_reg.* = (@as(u32, psel & 0x1F) << ra8_regs.pfs.ra8_pfs_bit_psel0) | ra8_regs.pfs.ra8_pfs_mask_pmr;
            ra8_regs.pfs.ra8_pfs_pwpr_lock();
        }
    }

    fn initOutputPinDirect(pin_code: u16, level: u8) void {
        const port_idx: u8 = @intCast((pin_code >> 8) & 0xFF);
        const pin_idx: u8 = @intCast(pin_code & 0xFF);
        if (ra8_regs.pfs.ra8_pfs_pmn(port_idx, pin_idx)) |pfs_reg| {
            ra8_regs.pfs.ra8_pfs_pwpr_unlock();
            var val: u32 = ra8_regs.pfs.ra8_pfs_mask_pdr;
            if (level != 0) val |= ra8_regs.pfs.ra8_pfs_mask_podr;
            pfs_reg.* = val;
            ra8_regs.pfs.ra8_pfs_pwpr_lock();
        }
    }

    fn initInputPinDirect(pin_code: u16) void {
        const port_idx: u8 = @intCast((pin_code >> 8) & 0xFF);
        const pin_idx: u8 = @intCast(pin_code & 0xFF);
        if (ra8_regs.pfs.ra8_pfs_pmn(port_idx, pin_idx)) |pfs_reg| {
            ra8_regs.pfs.ra8_pfs_pwpr_unlock();
            pfs_reg.* = 0;
            ra8_regs.pfs.ra8_pfs_pwpr_lock();
        }
    }

    fn readPinLevel(pin_code: u16) bool {
        if (comptime c6proto_opts.has_platform) {
            var level: u8 = 0;
            if (@import("ra8_hal").abi.ra8_gpio_read(pin_code, &level) != abi.ok) return false;
            return level != 0;
        } else if (comptime builtin.os.tag == .freestanding) {
            const port_idx: u8 = @intCast((pin_code >> 8) & 0xFF);
            const pin_idx: u5 = @intCast(pin_code & 0x0F);
            if (ra8_regs.port.ra8_port(port_idx)) |port_reg| {
                return (port_reg.PCNTR2 & (@as(u32, 1) << pin_idx)) != 0;
            }
        }
        return false;
    }

    fn writePinLevel(pin_code: u16, level: u8) void {
        if (comptime c6proto_opts.has_platform) {
            _ = @import("ra8_hal").abi.ra8_gpio_write(pin_code, level);
        } else if (comptime builtin.os.tag == .freestanding) {
            const port_idx: u8 = @intCast((pin_code >> 8) & 0xFF);
            const pin_idx: u5 = @intCast(pin_code & 0x0F);
            if (ra8_regs.port.ra8_port(port_idx)) |port_reg| {
                const bit: u32 = @as(u32, 1) << pin_idx;
                port_reg.PCNTR3 = if (level != 0) bit else (bit << 16);
            }
        }
    }

    pub fn readHandshake(self: *const Ra8SpiBHal) bool {
        if (!self.initialized) return false;
        const high = readPinLevel(self.cfg.pins.handshake);
        return if (self.cfg.pins.handshake_active_high) high else !high;
    }

    pub fn readDataReady(self: *const Ra8SpiBHal) bool {
        if (!self.initialized) return false;
        const high = readPinLevel(self.cfg.pins.data_ready);
        return if (self.cfg.pins.data_ready_active_high) high else !high;
    }

    pub fn setCs(self: *const Ra8SpiBHal, asserted: bool) void {
        if (!self.initialized) return;
        writePinLevel(self.cfg.pins.cs, self.cfg.pins.csLevel(asserted));
        if (asserted) {
            var spin: u32 = 0;
            while (spin < self.cfg.cs_setup_spins) : (spin += 1) {
                std.atomic.spinLoopHint();
            }
        }
    }

    pub fn setReset(self: *const Ra8SpiBHal, reset_active: bool) void {
        if (!self.initialized) return;
        if (self.cfg.pins.reset) |pin| {
            writePinLevel(pin, self.cfg.pins.resetLevel(reset_active));
        }
    }

    pub fn setBoot(self: *const Ra8SpiBHal, boot_active: bool) void {
        if (!self.initialized) return;
        if (self.cfg.pins.boot) |pin| {
            writePinLevel(pin, self.cfg.pins.bootLevel(boot_active));
        }
    }

    pub fn transfer(self: *const Ra8SpiBHal, tx: []const u8, rx: []u8) TransportError!void {
        if (!self.initialized) return error.NotInitialized;
        if (tx.len != rx.len) return error.InvalidFrameSize;
        if (tx.len == 0) return;

        if (comptime c6proto_opts.has_platform) {
            const err = @import("ra8_hal").abi.ra8_spi_write_read(
                self.cfg.channel,
                @ptrCast(tx.ptr),
                @ptrCast(rx.ptr),
                @intCast(tx.len),
                abi.ra8_spi_width_8,
            );
            if (err != abi.ok) return error.SpiTransferFailed;
            return;
        } else if (comptime builtin.os.tag == .freestanding) {
            const regs = ra8_regs.spi.ra8_spi(self.cfg.channel) orelse return error.InvalidChannel;
            for (tx, rx) |b, *out_b| {
                var spins: u32 = 0;
                while ((regs.SPSR & ra8_regs.spi.ra8_spsr_mask_sptef) == 0) : (spins += 1) {
                    if (spins >= poll_limit) return error.Timeout;
                }
                regs.SPDR = b;
                regs.SPSRC = ra8_regs.spi.ra8_spsrc_mask_sptefc;

                spins = 0;
                while ((regs.SPSR & ra8_regs.spi.ra8_spsr_mask_sprf) == 0) : (spins += 1) {
                    if (spins >= poll_limit) return error.Timeout;
                }
                out_b.* = @truncate(regs.SPDR);
                regs.SPSRC = ra8_regs.spi.ra8_spsrc_mask_sprfc;
            }
            return;
        } else {
            @memset(rx, 0);
        }
    }

    pub fn busHal(self: *Ra8SpiBHal) BusHal {
        return .{
            .ctx = @ptrCast(self),
            .readHandshake = &readHandshakeFn,
            .readDataReady = &readDataReadyFn,
            .setCs = &setCsFn,
            .setReset = &setResetFn,
            .setBoot = &setBootFn,
            .transfer = &transferFn,
        };
    }

    fn fromCtx(ctx: ?*anyopaque) ?*const Ra8SpiBHal {
        const ptr = ctx orelse return null;
        return @ptrCast(@alignCast(ptr));
    }

    fn readHandshakeFn(ctx: ?*anyopaque) bool {
        const self = fromCtx(ctx) orelse return false;
        return self.readHandshake();
    }

    fn readDataReadyFn(ctx: ?*anyopaque) bool {
        const self = fromCtx(ctx) orelse return false;
        return self.readDataReady();
    }

    fn setCsFn(ctx: ?*anyopaque, asserted: bool) void {
        const self = fromCtx(ctx) orelse return;
        self.setCs(asserted);
    }

    fn setResetFn(ctx: ?*anyopaque, reset_active: bool) void {
        const self = fromCtx(ctx) orelse return;
        self.setReset(reset_active);
    }

    fn setBootFn(ctx: ?*anyopaque, boot_active: bool) void {
        const self = fromCtx(ctx) orelse return;
        self.setBoot(boot_active);
    }

    fn transferFn(ctx: ?*anyopaque, tx: []const u8, rx: []u8) TransportError!void {
        const self = fromCtx(ctx) orelse return error.NotInitialized;
        return self.transfer(tx, rx);
    }
};

/// Result of classifying the RX buffer from one full-duplex ESP-Hosted SPI transaction.
pub const RxFrame = union(enum) {
    idle,
    data: struct {
        header: spi_frame.Header,
        payload: []const u8,
    },
    priv_init: struct {
        header: spi_frame.Header,
        payload: []const u8,
    },
    bad_checksum,
    malformed,
};

pub const TransportStats = struct {
    transactions: u32 = 0,
    frames_tx: u32 = 0,
    frames_rx: u32 = 0,
    idle_rx: u32 = 0,
    priv_init_rx: u32 = 0,
    bad_checksum: u32 = 0,
    malformed_rx: u32 = 0,
    spi_errors: u32 = 0,
};

/// Zero-heap ESP-Hosted-MCU SPI host transport using canonical 12-byte
/// `esp_payload_header` framing and 16-bit additive header+payload checksums.
pub const SpiHostTransport = struct {
    hal: BusHal,
    frame_bytes: u16 = spi_frame.Frame.bytes,
    tx_seq: u16 = 0,
    stats: TransportStats = .{},
    tx_wire: [spi_frame.Frame.bytes]u8 = @splat(0),
    rx_wire: [spi_frame.Frame.bytes]u8 = @splat(0),

    pub fn init(hal: BusHal) SpiHostTransport {
        return .{ .hal = hal };
    }

    pub fn initWithFrameBytes(hal: BusHal, frame_bytes: u16) TransportError!SpiHostTransport {
        if (frame_bytes <= spi_frame.Frame.header_bytes or frame_bytes > spi_frame.Frame.bytes) {
            return error.InvalidFrameSize;
        }
        return .{
            .hal = hal,
            .frame_bytes = frame_bytes,
        };
    }

    pub fn maxPayloadBytes(self: *const SpiHostTransport) u16 {
        return self.frame_bytes - spi_frame.Frame.header_bytes;
    }

    pub fn isHandshakeActive(self: *const SpiHostTransport) bool {
        return self.hal.readHandshake(self.hal.ctx);
    }

    pub fn isDataReady(self: *const SpiHostTransport) bool {
        return self.hal.readDataReady(self.hal.ctx);
    }

    pub fn isReadyForTransfer(self: *const SpiHostTransport) bool {
        return self.isHandshakeActive() or self.isDataReady();
    }

    /// Pulse the ESP32-C6 hardware reset pin (optionally strapping BOOT low for ROM loader).
    pub fn hardwareReset(self: *SpiHostTransport, enter_bootloader: bool) void {
        self.hal.setBoot(self.hal.ctx, enter_bootloader);
        self.hal.setReset(self.hal.ctx, true);
        if (self.hal.delayMs) |delay_fn| delay_fn(self.hal.ctx, 10);
        self.hal.setReset(self.hal.ctx, false);
        if (self.hal.delayMs) |delay_fn| delay_fn(self.hal.ctx, 20);
        if (enter_bootloader) {
            self.hal.setBoot(self.hal.ctx, false);
        }
    }

    /// Execute one full-duplex ESP-Hosted SPI frame transaction.
    /// When `tx_opts` is `null`, transmits a canonical ESP-Hosted idle filler frame.
    /// Returns a view into `self.rx_wire` valid until the next transaction.
    pub fn transactFrame(
        self: *SpiHostTransport,
        tx_opts: ?spi_frame.SealOptions,
        tx_payload: []const u8,
    ) TransportError!RxFrame {
        const wire_len: usize = self.frame_bytes;
        const tx_slice = self.tx_wire[0..wire_len];
        const rx_slice = self.rx_wire[0..wire_len];

        if (tx_opts) |opts_in| {
            if (tx_payload.len == 0 or tx_payload.len > self.maxPayloadBytes()) {
                return error.PayloadTooLarge;
            }
            var opts = opts_in;
            if (opts.seq_num == 0) {
                self.tx_seq +%= 1;
                if (self.tx_seq == 0) self.tx_seq = 1;
                opts.seq_num = self.tx_seq;
            }
            if (!spi_frame.packFrame(tx_slice, opts, tx_payload)) {
                return error.PayloadTooLarge;
            }
        } else {
            spi_frame.writeFiller(tx_slice);
        }

        @memset(rx_slice, 0);
        self.hal.setCs(self.hal.ctx, true);
        defer self.hal.setCs(self.hal.ctx, false);

        self.hal.transfer(self.hal.ctx, tx_slice, rx_slice) catch |err| {
            self.stats.spi_errors +%= 1;
            return err;
        };

        self.stats.transactions +%= 1;
        if (tx_opts != null) self.stats.frames_tx +%= 1;

        return self.classifyRx(rx_slice);
    }

    /// Execute an idle poll transaction (sends filler, clocks out any pending C6 RX frame).
    pub fn pollIdle(self: *SpiHostTransport) TransportError!RxFrame {
        return self.transactFrame(null, &.{});
    }

    /// Classify an already-captured wire RX buffer and update transport counters.
    pub fn classifyRx(self: *SpiHostTransport, raw: []const u8) RxFrame {
        switch (spi_frame.classify(raw)) {
            .idle => {
                self.stats.idle_rx +%= 1;
                return .idle;
            },
            .data => |view| {
                self.stats.frames_rx +%= 1;
                return .{ .data = .{
                    .header = view.header,
                    .payload = view.payload(raw),
                } };
            },
            .priv_init => |view| {
                self.stats.frames_rx +%= 1;
                self.stats.priv_init_rx +%= 1;
                return .{ .priv_init = .{
                    .header = view.header,
                    .payload = view.payload(raw),
                } };
            },
            .bad_checksum => {
                self.stats.bad_checksum +%= 1;
                return .bad_checksum;
            },
            .malformed => {
                self.stats.malformed_rx +%= 1;
                return .malformed;
            },
        }
    }

    /// Expose a `fw_c6link`-compatible transport vtable backed by this `SpiHostTransport`.
    pub fn fwC6linkTransport(self: *SpiHostTransport) abi.FwC6linkTransport {
        return .{
            .transfer = &c6linkTransferFn,
            .handshake_active = &c6linkHandshakeFn,
            .delay_ms = &c6linkDelayFn,
            .ctx = @ptrCast(self),
        };
    }

    fn c6linkTransferFn(ctx: ?*anyopaque, tx_opt: ?[*]const u8, rx_opt: ?[*]u8, len: u16) abi.Ra8Err {
        const ptr = ctx orelse return abi.null_ptr;
        const self: *SpiHostTransport = @ptrCast(@alignCast(ptr));
        const tx_p = tx_opt orelse return abi.null_ptr;
        const rx_p = rx_opt orelse return abi.null_ptr;
        if (len == 0 or len > spi_frame.Frame.bytes) return abi.invalid_size;

        self.hal.setCs(self.hal.ctx, true);
        defer self.hal.setCs(self.hal.ctx, false);

        self.hal.transfer(self.hal.ctx, tx_p[0..len], rx_p[0..len]) catch {
            self.stats.spi_errors +%= 1;
            return abi.spi_error;
        };
        self.stats.transactions +%= 1;
        return abi.ok;
    }

    fn c6linkHandshakeFn(ctx: ?*anyopaque) bool {
        const ptr = ctx orelse return false;
        const self: *SpiHostTransport = @ptrCast(@alignCast(ptr));
        return self.isHandshakeActive();
    }

    fn c6linkDelayFn(ctx: ?*anyopaque, ms: u16) void {
        const ptr = ctx orelse return;
        const self: *SpiHostTransport = @ptrCast(@alignCast(ptr));
        if (self.hal.delayMs) |delay_fn| delay_fn(self.hal.ctx, ms);
    }
};

// =============================================================================
// Unit Tests
// =============================================================================

test "PinConfig and SpiBConfig validate arbitrary board channels and reject invalid/duplicate pins" {
    const testing = std.testing;

    // Arbitrary SPI1 Port6 board config
    const spi1_cfg = SpiBConfig{
        .channel = 1,
        .baud_hz = 10_000_000,
        .pclka_hz = 125_000_000,
        .mode = 3,
        .pins = .{
            .cipo = encodePin(6, 1),
            .copi = encodePin(6, 2),
            .sck = encodePin(6, 3),
            .cs = encodePin(6, 4),
            .handshake = encodePin(6, 5),
            .data_ready = encodePin(6, 7),
            .reset = encodePin(6, 8),
            .boot = encodePin(6, 9),
        },
    };
    try spi1_cfg.validate();

    // Arbitrary SPI0 Port1/Port2 config with optional reset/boot omitted
    const spi0_cfg = SpiBConfig{
        .channel = 0,
        .baud_hz = 5_000_000,
        .pclka_hz = 120_000_000,
        .mode = 0,
        .pins = .{
            .sck = encodePin(1, 0),
            .copi = encodePin(1, 1),
            .cipo = encodePin(1, 2),
            .cs = encodePin(1, 3),
            .handshake = encodePin(2, 4),
            .data_ready = encodePin(2, 5),
            .cs_active_low = false,
            .handshake_active_high = false,
        },
    };
    try spi0_cfg.validate();
    try testing.expectEqual(abi.ra8_level_high, spi0_cfg.pins.csLevel(true));
    try testing.expectEqual(abi.ra8_level_low, spi0_cfg.pins.csLevel(false));

    // Invalid channel (>= 2)
    var bad_chan = spi1_cfg;
    bad_chan.channel = 2;
    try testing.expectError(error.InvalidChannel, bad_chan.validate());

    // Duplicate pin (cs == handshake)
    var dup_pin = spi1_cfg;
    dup_pin.pins.handshake = dup_pin.pins.cs;
    try testing.expectError(error.DuplicatePin, dup_pin.validate());

    // Duplicate optional boot pin matching reset pin
    var dup_opt = spi1_cfg;
    dup_opt.pins.boot = dup_opt.pins.reset;
    try testing.expectError(error.DuplicatePin, dup_opt.validate());

    // Out-of-range port (> 14) and pin (> 15)
    var bad_port = spi1_cfg;
    bad_port.pins.sck = encodePin(15, 0);
    try testing.expectError(error.InvalidPin, bad_port.validate());

    var bad_pin_num = spi1_cfg;
    bad_pin_num.pins.data_ready = encodePin(4, 16);
    try testing.expectError(error.InvalidPin, bad_pin_num.validate());

    // Invalid SPI mode (> 3) and zero baud
    var bad_mode = spi1_cfg;
    bad_mode.mode = 4;
    try testing.expectError(error.InvalidConfig, bad_mode.validate());

    var bad_baud = spi1_cfg;
    bad_baud.baud_hz = 0;
    try testing.expectError(error.InvalidConfig, bad_baud.validate());
}

test "Ra8SpiBHal lifecycle validates open/close and exposes BusHal" {
    const testing = std.testing;
    var hw = try Ra8SpiBHal.init(.{
        .channel = 1,
        .pins = .{
            .cipo = encodePin(6, 1),
            .copi = encodePin(6, 2),
            .sck = encodePin(6, 3),
            .cs = encodePin(6, 4),
            .handshake = encodePin(6, 5),
            .data_ready = encodePin(6, 7),
            .reset = encodePin(6, 8),
            .boot = encodePin(6, 9),
        },
    });
    const hal = hw.busHal();
    var tx: [16]u8 = @splat(0x5A);
    var rx: [16]u8 = @splat(0xAA);
    try testing.expectError(error.NotInitialized, hal.transfer(hal.ctx, &tx, &rx));

    try hw.open();
    try testing.expectError(error.AlreadyInitialized, hw.open());
    try hal.transfer(hal.ctx, &tx, &rx);
    try testing.expectEqual(@as(u8, 0), rx[0]);

    hw.close();
    try testing.expectError(error.NotInitialized, hal.transfer(hal.ctx, &tx, &rx));
}

test "SpiHostTransport frames ESP-Hosted SPI transactions with header checksums and CS bracketing" {
    const testing = std.testing;

    const MockBus = struct {
        hs: bool = true,
        dr: bool = false,
        cs_asserted: bool = false,
        cs_edges: u32 = 0,
        reset_pulses: u32 = 0,
        boot_seen_during_reset: bool = false,
        boot_state: bool = false,
        delay_total_ms: u32 = 0,
        fail_next: bool = false,
        last_tx: [spi_frame.Frame.bytes]u8 = @splat(0),
        last_tx_len: usize = 0,
        next_rx: [spi_frame.Frame.bytes]u8 = @splat(0),

        fn hal(self: *@This()) BusHal {
            return .{
                .ctx = @ptrCast(self),
                .readHandshake = &readHs,
                .readDataReady = &readDr,
                .setCs = &setCs,
                .setReset = &setReset,
                .setBoot = &setBoot,
                .transfer = &xfer,
                .delayMs = &delayMs,
            };
        }

        fn from(ctx: ?*anyopaque) *@This() {
            return @ptrCast(@alignCast(ctx.?));
        }
        fn readHs(ctx: ?*anyopaque) bool {
            return from(ctx).hs;
        }
        fn readDr(ctx: ?*anyopaque) bool {
            return from(ctx).dr;
        }
        fn setCs(ctx: ?*anyopaque, asserted: bool) void {
            const m = from(ctx);
            m.cs_asserted = asserted;
            m.cs_edges += 1;
        }
        fn setReset(ctx: ?*anyopaque, active: bool) void {
            const m = from(ctx);
            if (active) {
                m.reset_pulses += 1;
                if (m.boot_state) m.boot_seen_during_reset = true;
            }
        }
        fn setBoot(ctx: ?*anyopaque, active: bool) void {
            from(ctx).boot_state = active;
        }
        fn delayMs(ctx: ?*anyopaque, ms: u16) void {
            from(ctx).delay_total_ms += ms;
        }
        fn xfer(ctx: ?*anyopaque, tx: []const u8, rx: []u8) TransportError!void {
            const m = from(ctx);
            if (!m.cs_asserted) return error.SpiTransferFailed;
            if (m.fail_next) {
                m.fail_next = false;
                return error.SpiTransferFailed;
            }
            @memcpy(m.last_tx[0..tx.len], tx);
            m.last_tx_len = tx.len;
            @memcpy(rx, m.next_rx[0..rx.len]);
        }
    };

    var mock = MockBus{};
    var tr = try SpiHostTransport.initWithFrameBytes(mock.hal(), 256);

    // Prepare a valid ESP-Hosted RX frame from the C6 coprocessor.
    const rx_payload = "HELLO-C6";
    try testing.expect(spi_frame.packFrame(mock.next_rx[0..256], .{
        .if_type = .serial,
        .if_num = 0,
        .seq_num = 7,
    }, rx_payload));

    const tx_payload = "PING-HOST";
    const rx = try tr.transactFrame(.{ .if_type = .hci, .pkt_type = 0x01 }, tx_payload);

    // CS must have been asserted during transfer and deasserted afterward.
    try testing.expect(!mock.cs_asserted);
    try testing.expectEqual(@as(u32, 2), mock.cs_edges);

    // Outbound frame must pass canonical ESP-Hosted header + checksum validation.
    switch (spi_frame.classify(mock.last_tx[0..mock.last_tx_len])) {
        .data => |view| {
            try testing.expectEqual(spi_frame.IfType.hci, view.header.if_type);
            try testing.expectEqual(@as(u8, 0x01), view.header.pkt_type);
            try testing.expectEqual(@as(u16, 1), view.header.seq_num);
            try testing.expectEqualStrings(tx_payload, view.payload(mock.last_tx[0..mock.last_tx_len]));
        },
        else => return error.TestUnexpectedResult,
    }

    // Inbound frame must be classified accurately.
    switch (rx) {
        .data => |d| {
            try testing.expectEqual(spi_frame.IfType.serial, d.header.if_type);
            try testing.expectEqual(@as(u16, 7), d.header.seq_num);
            try testing.expectEqualStrings(rx_payload, d.payload);
        },
        else => return error.TestUnexpectedResult,
    }

    // Corrupt RX checksum byte -> classified as .bad_checksum and counted.
    mock.next_rx[spi_frame.Frame.header_bytes] ^= 0xFF;
    try testing.expectEqual(RxFrame.bad_checksum, try tr.pollIdle());
    try testing.expectEqual(@as(u32, 1), tr.stats.bad_checksum);

    // SPI error still deasserts CS cleanly and increments spi_errors.
    mock.fail_next = true;
    try testing.expectError(error.SpiTransferFailed, tr.pollIdle());
    try testing.expect(!mock.cs_asserted);
    try testing.expectEqual(@as(u32, 1), tr.stats.spi_errors);

    // Hardware reset sequences BOOT and RESET properly.
    tr.hardwareReset(true);
    try testing.expectEqual(@as(u32, 1), mock.reset_pulses);
    try testing.expect(mock.boot_seen_during_reset);
    try testing.expect(!mock.boot_state);
    try testing.expect(mock.delay_total_ms >= 30);

    // fw_c6link vtable bridge executes cleanly.
    const c6_tr = tr.fwC6linkTransport();
    var raw_tx: [64]u8 = @splat(0x11);
    var raw_rx: [64]u8 = @splat(0);
    try testing.expect(c6_tr.handshake_active.?(c6_tr.ctx));
    try testing.expectEqual(abi.ok, c6_tr.transfer.?(c6_tr.ctx, &raw_tx, &raw_rx, 64));
    try testing.expect(!mock.cs_asserted);
}
