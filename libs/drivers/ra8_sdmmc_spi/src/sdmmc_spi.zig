//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported SPI-mode SD card driver core (`ra8_sdmmc_spi`),
//! pure-Zig SDMMC-over-SPI driver. This half owns the single driver-state
//! object and every low-level transport, framing and identification helper
//! shared with the block-I/O helpers to the block-I/O
//! translation unit, which is still C and still calls straight into these
//! symbols.
//!
//! Nothing here caches a callback: every byte still goes through
//! `sdmmc_state.transport`, so a suite that swaps the transport
//! between calls sees the swap immediately, exactly as under the C.

const builtin = @import("builtin");
const std = @import("std");
pub const core = @import("internal/root.zig");

pub const Transport = core.Transport;
pub const State = core.State;
pub const CardType = core.CardType;

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@sizeOf(Transport) == ptr * 4);
    std.debug.assert(@offsetOf(State, "transport") == 0);
    std.debug.assert(@offsetOf(State, "card_type") == ptr * 4);
    std.debug.assert(@sizeOf(State) == std.mem.alignForward(
        usize,
        @offsetOf(State, "initialized") + 1,
        ptr,
    ));
}

const log = @import("fw_core").log;
const hal_abi = @import("ra8_hal").abi;
fn ra8_log_emit_error(t: [:0]const u8, m: [:0]const u8) void {
    log.emitError(t.ptr, m.ptr);
}
fn ra8_log_emit_error_val(t: [:0]const u8, m: [:0]const u8, v: u32) void {
    log.emitErrorVal(t.ptr, m.ptr, v);
}

const tag = "SDSPI";

/// `RA8_RETURN_ON_ERROR`: the message line then the numeric line.
fn logError(message: [:0]const u8, code: u16) void {
    ra8_log_emit_error(tag, message);
    ra8_log_emit_error_val(tag, "Error", @as(u32, code));
}

/// The module's one external definition of the shared driver state.
pub var sdmmc_state: State = .{};
fn getState() *State {
    return &sdmmc_state;
}

// CRC helpers (public API, exported for unit-test coverage)

pub fn ra8_sdmmc_spi_crc7(data: ?[*]const u8, len: u32) u8 {
    const bytes = data orelse return 0;
    return core.crc7(bytes[0..len]);
}

pub fn ra8_sdmmc_spi_crc16(data: ?[*]const u8, len: u32) u16 {
    const bytes = data orelse return 0;
    return core.crc16(bytes[0..len]);
}

// Low-level byte exchange

fn xfer(tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
    const f = getState().transport.xfer orelse return core.err.null_ptr;
    return f(getState().transport.ctx, tx, rx, len);
}

fn chipSelect(asserted: bool) u16 {
    const f = getState().transport.cs orelse return core.err.null_ptr;
    return f(getState().transport.ctx, asserted);
}

fn xferOne(tx: u8, rx: ?*u8) u16 {
    const tx_buf = [1]u8{tx};
    var rx_buf = [1]u8{0};
    const rc = xfer(&tx_buf, &rx_buf, 1);
    if (rc != core.err.ok) return rc;
    if (rx) |out| out.* = rx_buf[0];
    return core.err.ok;
}

fn sendIdle(n: u32) u16 {
    var byte: u8 = 0;
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const rc = xferOne(core.token.idle, &byte);
        if (rc != core.err.ok) return rc;
    }
    return core.err.ok;
}

fn csAssert() u16 {
    const rc = chipSelect(true);
    if (rc != core.err.ok) return rc;
    return sendIdle(1);
}

fn csRelease() u16 {
    const rc = chipSelect(false);
    if (rc != core.err.ok) return rc;
    return sendIdle(1);
}

// Command framing and responses

/// Poll bounded idle bytes until the card presents an R1 token.
fn readR1(out_r1: ?*u8) u16 {
    var i: u32 = 0;
    while (i < core.proto.max_r1_wait_bytes) : (i += 1) {
        var byte: u8 = 0;
        const rc = xferOne(core.token.idle, &byte);
        if (rc != core.err.ok) return rc;
        if (core.isR1(byte)) {
            if (out_r1) |out| out.* = byte;
            return core.err.ok;
        }
    }
    return core.err.hw_timeout;
}

fn sendCommand(command: u8, arg: u32, out_r1: ?*u8) u16 {
    var frame: [6]u8 = undefined;
    core.buildFrame(command, arg, &frame);
    var rx_dummy: [6]u8 = undefined;
    const rc = xfer(&frame, &rx_dummy, core.cmd_frame_bytes);
    if (rc != core.err.ok) return rc;
    return readR1(out_r1);
}

fn sendAcmd(acmd: u8, arg: u32, out_r1: ?*u8) u16 {
    var r1: u8 = 0;
    const rc = sendCommand(core.cmd.app_cmd, 0, &r1);
    if (rc != core.err.ok) return rc;
    return sendCommand(acmd, arg, out_r1);
}

/// CMD12 cannot reuse `send_command`: one stuff byte follows the frame on an
/// interrupted read stream and its value is undefined, so a bit-7-clear
/// garbage byte would be mistaken for R1. Discard that byte first.
fn sendStopTransmission(out_r1: ?*u8) u16 {
    var frame: [6]u8 = undefined;
    core.buildFrame(core.cmd.stop_transmission, 0, &frame);
    var rx_dummy: [6]u8 = undefined;
    var rc = xfer(&frame, &rx_dummy, core.cmd_frame_bytes);
    if (rc != core.err.ok) return rc;
    rc = sendIdle(1);
    if (rc != core.err.ok) return rc;
    return readR1(out_r1);
}

/// Read the four-byte tail of an R3 or R7 response. A transport that refuses
/// the bulk transfer is retried byte by byte, which keeps single-byte-only
/// transports working; the C had the same fallback.
fn readR3OrR7Tail(out_word: *u32) u16 {
    var bytes = [4]u8{ 0, 0, 0, 0 };
    var rc = xfer(null, &bytes, 4);
    if (rc != core.err.ok) {
        var i: u32 = 0;
        while (i < 4) : (i += 1) {
            rc = xferOne(core.token.idle, &bytes[i]);
            if (rc != core.err.ok) return rc;
        }
    }
    out_word.* = core.tailWord(bytes);
    return core.err.ok;
}

// Bounded waits

fn waitDataToken() u16 {
    var i: u32 = 0;
    while (i < core.proto.max_data_token_polls) : (i += 1) {
        var byte: u8 = 0;
        const rc = xferOne(core.token.idle, &byte);
        if (rc != core.err.ok) return rc;
        if (byte == core.token.data_start_single) return core.err.ok;
        if ((byte & 0xF0) == 0) return core.err.protocol_error;
    }
    return core.err.hw_timeout;
}

fn waitNotBusyBounded(max_polls: u32) u16 {
    var i: u32 = 0;
    while (i < max_polls) : (i += 1) {
        var byte: u8 = 0;
        const rc = xferOne(core.token.idle, &byte);
        if (rc != core.err.ok) return rc;
        if (byte == core.token.idle) return core.err.ok;
    }
    return core.err.hw_timeout;
}

fn waitNotBusy() u16 {
    return waitNotBusyBounded(core.proto.max_busy_poll_bytes);
}

// Transport validation

// Identification sequence

/// Best-effort unstick of a card left mid-stream: release, clock idle, then
/// stop-token, flush, CMD12 and release again. Every step's result is
/// deliberately discarded, as in the C; the caller retries the probe.
fn recoverStuckCard() void {
    _ = chipSelect(false);
    _ = sendIdle(core.proto.recover_idle_bytes);

    if (chipSelect(true) != core.err.ok) return;
    _ = xferOne(core.token.stop_multi, null);
    _ = sendIdle(core.proto.recover_flush_bytes);
    _ = waitNotBusy();

    var r1: u8 = 0;
    _ = sendCommand(core.cmd.stop_transmission, 0, &r1);
    _ = waitNotBusy();
    _ = chipSelect(false);

    _ = sendIdle(core.proto.recover_idle_bytes);
}

fn wakeCard() u16 {
    const rc = chipSelect(false);
    if (rc != core.err.ok) return rc;
    return sendIdle(core.wakeIdleBytes());
}

fn sendCmd0() u16 {
    var rc = csAssert();
    if (rc != core.err.ok) return rc;
    var r1: u8 = 0;
    rc = sendCommand(core.cmd.go_idle_state, 0, &r1);
    _ = csRelease();
    if (rc != core.err.ok) return rc;
    if (r1 != core.r1.idle_state) return core.err.protocol_error;
    return core.err.ok;
}

fn sendCmd8(out_is_v2: *bool) u16 {
    var rc = csAssert();
    if (rc != core.err.ok) return rc;
    var r1: u8 = 0;
    rc = sendCommand(
        core.cmd.send_if_cond,
        core.proto.cmd8_arg_check_pattern,
        &r1,
    );
    if (rc != core.err.ok) {
        _ = csRelease();
        return rc;
    }
    if (core.cmd8SaysLegacy(r1)) {
        out_is_v2.* = false;
        _ = csRelease();
        return core.err.ok;
    }
    var echo: u32 = 0;
    rc = readR3OrR7Tail(&echo);
    _ = csRelease();
    if (rc != core.err.ok) return rc;
    if (!core.echoMatches(echo)) return core.err.protocol_error;
    out_is_v2.* = true;
    return core.err.ok;
}

fn acmd41Loop(is_v2: bool) u16 {
    const arg: u32 = if (is_v2) core.proto.acmd41_arg_hcs else 0;
    var i: u32 = 0;
    while (i < core.proto.max_acmd41_attempts) : (i += 1) {
        var rc = csAssert();
        if (rc != core.err.ok) return rc;
        var r1: u8 = 0;
        rc = sendAcmd(core.cmd.acmd_sd_send_op_cond, arg, &r1);
        _ = csRelease();
        if (rc != core.err.ok) return rc;
        if (core.acmd41Done(r1)) return core.err.ok;
    }
    return core.err.hw_init_failed;
}

fn readOcr(out_is_hc: *bool) u16 {
    var rc = csAssert();
    if (rc != core.err.ok) return rc;
    var r1: u8 = 0;
    rc = sendCommand(core.cmd.read_ocr, 0, &r1);
    if (rc != core.err.ok) {
        _ = csRelease();
        return rc;
    }
    var ocr: u32 = 0;
    rc = readR3OrR7Tail(&ocr);
    _ = csRelease();
    if (rc != core.err.ok) return rc;
    out_is_hc.* = core.ocrIsHighCapacity(ocr);
    return core.err.ok;
}

fn readCsd(out_blocks: *u32) u16 {
    var rc = csAssert();
    if (rc != core.err.ok) return rc;
    var r1: u8 = 0;
    rc = sendCommand(core.cmd.send_csd, 0, &r1);
    if (rc != core.err.ok) {
        _ = csRelease();
        return rc;
    }
    if (r1 != 0) {
        _ = csRelease();
        return core.err.protocol_error;
    }
    rc = waitDataToken();
    if (rc != core.err.ok) {
        _ = csRelease();
        return rc;
    }
    var csd: [16]u8 = @splat(0);
    var i: u32 = 0;
    while (i < core.csd_response_len) : (i += 1) {
        rc = xferOne(core.token.idle, &csd[i]);
        if (rc != core.err.ok) {
            _ = csRelease();
            return rc;
        }
    }
    // The two CRC16 bytes are clocked and dropped, as in the C.
    var crc_bytes = [2]u8{ 0, 0 };
    _ = xferOne(core.token.idle, &crc_bytes[0]);
    _ = xferOne(core.token.idle, &crc_bytes[1]);
    _ = csRelease();
    out_blocks.* = core.csdToBlocks(&csd);
    if (out_blocks.* == 0) return core.err.protocol_error;
    return core.err.ok;
}

fn setBlockLen() u16 {
    var rc = csAssert();
    if (rc != core.err.ok) return rc;
    var r1: u8 = 0;
    rc = sendCommand(core.cmd.set_blocklen, core.block_size, &r1);
    _ = csRelease();
    if (rc != core.err.ok) return rc;
    if (r1 != 0) return core.err.protocol_error;
    return core.err.ok;
}

fn probeCard(out_is_v2: *bool, out_is_hc: *bool) u16 {
    var rc = wakeCard();
    if (rc == core.err.ok) rc = sendCmd0();
    var attempt: u32 = 0;
    while (rc != core.err.ok and attempt < core.proto.max_recover_attempts) : (attempt += 1) {
        recoverStuckCard();
        rc = wakeCard();
        if (rc == core.err.ok) rc = sendCmd0();
    }
    if (rc != core.err.ok) return rc;
    rc = sendCmd8(out_is_v2);
    if (rc != core.err.ok) return rc;
    rc = acmd41Loop(out_is_v2.*);
    if (rc != core.err.ok) return rc;
    out_is_hc.* = false;
    if (out_is_v2.*) rc = readOcr(out_is_hc);
    return rc;
}

/// CMD0 / CMD8 / ACMD41 / CMD58 / CMD9 / CMD16, then publish the card class
/// and capacity. Only CMD9 and CMD16 log on failure, as in the C.
pub fn sdmmc_run_init_sequence() u16 {
    var is_v2 = false;
    var is_hc = false;
    var rc = probeCard(&is_v2, &is_hc);
    if (rc != core.err.ok) return rc;

    var blocks: u32 = 0;
    rc = readCsd(&blocks);
    if (rc != core.err.ok) {
        logError("CMD9 SEND_CSD", rc);
        return rc;
    }
    rc = setBlockLen();
    if (rc != core.err.ok) {
        logError("CMD16 SET_BLOCKLEN", rc);
        return rc;
    }
    getState().card_type = @backingInt(core.classifyCard(is_v2, is_hc));
    getState().capacity_blocks = blocks;
    return core.err.ok;
}

// Block I/O and the SCI transport factory

pub const SciPins = core.SciPins;
pub const SciSpiCfg = core.SciSpiCfg;
pub const FsBackend = core.FsBackend;

/// `ra8_pin_interface`, whole
/// vtable in declaration order so the layout matches what the C side hands
/// back through the pointer.
const PinInterface = extern struct {
    output_init: ?*const fn (ctx: ?*anyopaque, pin: u16, init_level: u8) u16,
    input_init: ?*const fn (ctx: ?*anyopaque, pin: u16, pull: u8) u16,
    write: ?*const fn (ctx: ?*anyopaque, pin: u16, level: u8) u16,
    read: ?*const fn (ctx: ?*anyopaque, pin: u16, out_level: ?*u8) u16,
    toggle: ?*const fn (ctx: ?*anyopaque, pin: u16) u16,
    release: ?*const fn (ctx: ?*anyopaque, pin: u16) u16,
    ctx: ?*anyopaque,
};

fn ra8_sci_spi_init(channel: u8, cfg: ?*const core.SciSpiCfg) u16 {
    return hal_abi.ra8_sci_spi_init(channel, @ptrCast(cfg));
}
const ra8_sci_spi_set_clock = hal_abi.ra8_sci_spi_set_clock;
const ra8_sci_spi_xfer = hal_abi.ra8_sci_spi_xfer;

fn ra8_pin_interface_default() *const PinInterface {
    return @ptrCast(@alignCast(hal_abi.ra8_pin_interface_default()));
}
const ra8_pfs_route_peripheral = hal_abi.ra8_pfs_route_peripheral;

// Convenience SCI Simple-SPI transport factory (Pmod SD on EK-RA8D2)

/// Single-shot bus context backing the factory's transport callbacks. Only
/// one SD bus may be brought up through the factory at a time, exactly as
/// under the C.
var s_sci_ctx: core.SciBusCtx = .{};

fn sciTransportSetClock(ctx: ?*anyopaque, hz: u32) u16 {
    const raw = ctx orelse {
        ra8_log_emit_error(tag, "ctx");
        return core.err.null_ptr;
    };
    const c: *const core.SciBusCtx = @ptrCast(@alignCast(raw));
    return ra8_sci_spi_set_clock(c.channel, hz, c.pclka_hz);
}

fn sciTransportCs(ctx: ?*anyopaque, asserted: bool) u16 {
    const raw = ctx orelse {
        ra8_log_emit_error(tag, "ctx");
        return core.err.null_ptr;
    };
    const c: *const core.SciBusCtx = @ptrCast(@alignCast(raw));
    const pins = ra8_pin_interface_default();
    return pins.write.?(pins.ctx, c.cs, if (asserted) core.level.low else core.level.high);
}

fn sciTransportXfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
    const raw = ctx orelse {
        ra8_log_emit_error(tag, "ctx");
        return core.err.null_ptr;
    };
    const c: *const core.SciBusCtx = @ptrCast(@alignCast(raw));
    return ra8_sci_spi_xfer(c.channel, tx, rx, len);
}

/// Route the four Pmod SPI pins and bring up the SCI channel at the SD
/// power-on clock. Every pin is routed in order and the first failure
/// returns, leaving the remaining pins untouched.
fn sciTransportBringup(channel: u8, pclk_hz: u32, pins: *const SciPins) u16 {
    var code = ra8_pfs_route_peripheral(pins.sck, core.psel_sci_async, "sdspi.sck");
    if (code != core.err.ok) return code;
    code = ra8_pfs_route_peripheral(pins.cipo, core.psel_sci_async, "sdspi.cipo");
    if (code != core.err.ok) return code;
    code = ra8_pfs_route_peripheral(pins.copi, core.psel_sci_async, "sdspi.copi");
    if (code != core.err.ok) return code;
    const pin_if = ra8_pin_interface_default();
    code = pin_if.output_init.?(pin_if.ctx, pins.cs, core.level.high);
    if (code != core.err.ok) return code;
    const spi_cfg: core.SciSpiCfg = .{
        .baud_hz = core.clock_init_hz,
        .pclk_hz = pclk_hz,
        .mode = core.spi_mode_0,
        .lsb_first = false,
    };
    return ra8_sci_spi_init(channel, &spi_cfg);
}

pub fn ra8_sdmmc_spi_transport_sci(
    sci_channel: u8,
    pclk_hz: u32,
    pins: ?*const SciPins,
    out: ?*Transport,
) u16 {
    const p = pins orelse {
        ra8_log_emit_error(tag, "pins");
        return core.err.null_ptr;
    };
    const o = out orelse {
        ra8_log_emit_error(tag, "out");
        return core.err.null_ptr;
    };
    if (!core.factoryPclkOk(pclk_hz)) return core.err.invalid_arg;

    const code = sciTransportBringup(sci_channel, pclk_hz, p);
    if (code != core.err.ok) return code;

    s_sci_ctx.channel = sci_channel;
    s_sci_ctx.pclka_hz = pclk_hz;
    s_sci_ctx.cs = p.cs;

    o.set_clock = &sciTransportSetClock;
    o.cs = &sciTransportCs;
    o.xfer = &sciTransportXfer;
    o.ctx = @ptrCast(&s_sci_ctx);
    return core.err.ok;
}

// Lifecycle

/// Adopt the transport, clear the probe results and drop the bus to the
/// mandatory init clock. A second init without a deinit is refused.
fn prepareInit(transport: *const Transport) u16 {
    if (getState().initialized) {
        ra8_log_emit_error(tag, "already initialized");
        return core.err.invalid_state;
    }
    getState().transport = transport.*;
    getState().card_type = @backingInt(CardType.unknown);
    getState().capacity_blocks = 0;
    const f = getState().transport.set_clock orelse return core.err.null_ptr;
    return f(getState().transport.ctx, core.clock_init_hz);
}

/// Bump the bus to the data clock and only then publish the handle as
/// initialised: a failed retune leaves the driver closed.
fn finalizeInit() u16 {
    const f = getState().transport.set_clock orelse return core.err.null_ptr;
    const code = f(getState().transport.ctx, core.clock_data_hz);
    if (code != core.err.ok) return code;
    getState().initialized = true;
    return core.err.ok;
}

pub fn ra8_sdmmc_spi_init(transport: ?*const Transport) u16 {
    var code = core.validateTransport(transport);
    if (code != core.err.ok) {
        logError("transport invalid", code);
        return code;
    }
    code = prepareInit(transport.?);
    if (code != core.err.ok) {
        logError("prepare init", code);
        return code;
    }
    code = sdmmc_run_init_sequence();
    if (code != core.err.ok) {
        logError("SD init sequence", code);
        return code;
    }
    code = finalizeInit();
    if (code != core.err.ok) {
        logError("finalize init", code);
        return code;
    }
    return core.err.ok;
}

pub fn ra8_sdmmc_spi_deinit() u16 {
    getState().initialized = false;
    getState().card_type = @backingInt(CardType.unknown);
    getState().capacity_blocks = 0;
    return core.err.ok;
}

// Shared command / data helpers

fn lbaArg(lba: u32) u32 {
    return core.lbaToArg(getState().card_type, lba);
}

/// One command inside its own CS frame that must answer a clean R1.
fn cmdRequireReady(command: u8, arg: u32) u16 {
    var code = csAssert();
    if (code != core.err.ok) return code;
    var r1: u8 = 0;
    code = sendCommand(command, arg, &r1);
    _ = csRelease();
    if (code != core.err.ok) return code;
    if (r1 != 0) return core.err.protocol_error;
    return core.err.ok;
}

/// CMD32/CMD33 to set the range, then CMD38 and a long busy wait: a bulk
/// erase can hold the card busy for seconds.
fn eraseRange(lba: u32, count: u32) u16 {
    var code = cmdRequireReady(core.cmd.erase_wr_blk_start, lbaArg(lba));
    if (code != core.err.ok) return code;
    code = cmdRequireReady(core.cmd.erase_wr_blk_end, lbaArg(core.eraseEndLba(lba, count)));
    if (code != core.err.ok) return code;

    code = csAssert();
    if (code != core.err.ok) return code;
    var r1: u8 = 0;
    code = sendCommand(core.cmd.erase, 0, &r1);
    if (code != core.err.ok) {
        _ = csRelease();
        return code;
    }
    if (r1 != 0) {
        _ = csRelease();
        return core.err.protocol_error;
    }
    code = waitNotBusyBounded(core.proto.max_erase_poll_bytes);
    _ = csRelease();
    return code;
}

fn readBlockPayload(buf: *[core.block_size]u8) u16 {
    const code = xfer(null, buf, core.block_size);
    if (code == core.err.ok) return core.err.ok;
    // Some transports require non-NULL tx or reject bulk reads -- fall back to per-byte.
    for (buf) |*slot| {
        const byte_code = xferOne(core.token.idle, slot);
        if (byte_code != core.err.ok) return byte_code;
    }
    return core.err.ok;
}

/// Read the two trailing CRC bytes and check them against the payload. The
/// two exchanges are deliberately unchecked, exactly as the C left them: a
/// transport fault shows up as a CRC mismatch.
fn readBlockCrcCheck(buf: *const [core.block_size]u8) u16 {
    var crc_hi: u8 = 0;
    var crc_lo: u8 = 0;
    _ = xferOne(core.token.idle, &crc_hi);
    _ = xferOne(core.token.idle, &crc_lo);
    const expected = core.crc16(buf);
    if (expected != core.crcFromBytes(crc_hi, crc_lo)) return core.err.crc_mismatch;
    return core.err.ok;
}

fn readDataPhase(lba: u32, buf: *[core.block_size]u8) u16 {
    var r1: u8 = 0;
    var code = sendCommand(core.cmd.read_single_block, lbaArg(lba), &r1);
    if (code != core.err.ok) return code;
    if (r1 != 0) return core.err.protocol_error;
    code = waitDataToken();
    if (code != core.err.ok) return code;
    code = readBlockPayload(buf);
    if (code != core.err.ok) return code;
    return readBlockCrcCheck(buf);
}

// Read paths

pub fn ra8_sdmmc_spi_read_block(lba: u32, buf: ?[*]u8) u16 {
    const dst = buf orelse {
        ra8_log_emit_error(tag, "buf is null");
        return core.err.null_ptr;
    };
    if (!getState().initialized) return core.err.invalid_state;
    if (!core.singleBlockInRange(getState().capacity_blocks, lba)) {
        return core.err.out_of_range;
    }
    const code = csAssert();
    if (code != core.err.ok) {
        logError("cs assert", code);
        return code;
    }
    const result = readDataPhase(lba, dst[0..core.block_size]);
    _ = csRelease();
    return result;
}

/// Drain `count` streamed blocks (token + payload + CRC) of an open CMD18.
fn readMultiStream(buf: []u8, count: u32) u16 {
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const off = @as(usize, i) * core.block_size;
        const block = buf[off..][0..core.block_size];
        var code = waitDataToken();
        if (code != core.err.ok) return code;
        code = readBlockPayload(block);
        if (code != core.err.ok) return code;
        code = readBlockCrcCheck(block);
        if (code != core.err.ok) return code;
    }
    return core.err.ok;
}

fn readMultiStop() u16 {
    var r1: u8 = 0;
    const code = sendStopTransmission(&r1);
    if (code != core.err.ok) return code;
    if (r1 != 0) {
        _ = waitNotBusy();
        return core.err.protocol_error;
    }
    return waitNotBusy();
}

pub fn ra8_sdmmc_spi_read_blocks(lba: u32, buf: ?[*]u8, count: u32) u16 {
    const dst = buf orelse {
        ra8_log_emit_error(tag, "buf is null");
        return core.err.null_ptr;
    };
    if (!getState().initialized) return core.err.invalid_state;
    if (count == 0) return core.err.ok;
    if (!core.multiBlockInRange(getState().capacity_blocks, lba, count)) {
        return core.err.out_of_range;
    }
    if (count == 1) return ra8_sdmmc_spi_read_block(lba, dst);

    var code = csAssert();
    if (code != core.err.ok) {
        logError("cs assert", code);
        return code;
    }
    var r1: u8 = 0;
    code = sendCommand(core.cmd.read_multi_block, lbaArg(lba), &r1);
    if (code != core.err.ok or r1 != 0) {
        _ = csRelease();
        return if (code != core.err.ok) code else core.err.protocol_error;
    }
    code = readMultiStream(dst[0 .. @as(usize, count) * core.block_size], count);
    // CMD12 runs on the success AND the abort path: the card keeps streaming
    // read data until it sees STOP_TRANSMISSION, so it must leave the data
    // state before CS is released or the next command collides with the
    // still-open stream. A stream error takes precedence over a stop error.
    const stop_code = readMultiStop();
    _ = csRelease();
    if (code != core.err.ok) return code;
    return stop_code;
}

// Write paths

/// One data block: N_WR pad, start token, payload, CRC16, then the
/// data-response token and the programming busy wait.
fn writeDataBlock(buf: *const [core.block_size]u8, start_token: u8) u16 {
    var code = sendIdle(1); // N_WR pad (spec >= 1 byte).
    if (code != core.err.ok) return code;
    code = xferOne(start_token, null);
    if (code != core.err.ok) return code;

    const f = getState().transport.xfer;
    code = if (f) |xf|
        xf(getState().transport.ctx, buf, null, core.block_size)
    else
        core.err.null_ptr;
    if (code != core.err.ok) {
        // Some transports require non-NULL rx -- fall back to per-byte.
        for (buf) |byte| {
            var dummy: u8 = 0;
            code = xferOne(byte, &dummy);
            if (code != core.err.ok) return code;
        }
    }

    const crc = core.crcBytes(core.crc16(buf));
    _ = xferOne(crc[0], null);
    _ = xferOne(crc[1], null);

    var response: u8 = core.token.idle;
    var polls: u32 = 0;
    while (polls < core.proto.max_r1_wait_bytes) : (polls += 1) {
        code = xferOne(core.token.idle, &response);
        if (code != core.err.ok) return code;
        if (response != core.token.idle) break;
    }
    if (!core.dataResponseAccepted(response)) {
        _ = waitNotBusy();
        return core.err.protocol_error;
    }
    return waitNotBusy();
}

pub fn ra8_sdmmc_spi_write_block(lba: u32, buf: ?[*]const u8) u16 {
    const src = buf orelse {
        ra8_log_emit_error(tag, "buf is null");
        return core.err.null_ptr;
    };
    if (!getState().initialized) return core.err.invalid_state;
    if (!core.singleBlockInRange(getState().capacity_blocks, lba)) {
        return core.err.out_of_range;
    }
    var code = csAssert();
    if (code != core.err.ok) {
        logError("cs assert", code);
        return code;
    }
    var r1: u8 = 0;
    code = sendCommand(core.cmd.write_single_block, lbaArg(lba), &r1);
    if (code != core.err.ok) {
        _ = csRelease();
        return code;
    }
    if (r1 != 0) {
        _ = csRelease();
        return core.err.protocol_error;
    }
    const result = writeDataBlock(src[0..core.block_size], core.token.data_start_single);
    _ = csRelease();
    return result;
}

/// Stream `count` blocks with the multi-block start token, then the
/// stop-tran token and the final busy wait.
fn writeMultiStream(buf: []const u8, count: u32) u16 {
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const off = @as(usize, i) * core.block_size;
        const code = writeDataBlock(
            buf[off..][0..core.block_size],
            core.token.data_start_multi,
        );
        if (code != core.err.ok) {
            _ = sendIdle(1);
            _ = xferOne(core.token.stop_multi, null);
            _ = sendIdle(1);
            _ = waitNotBusy();
            return code;
        }
    }
    var stop_rc = sendIdle(1);
    if (stop_rc != core.err.ok) return stop_rc;
    stop_rc = xferOne(core.token.stop_multi, null);
    if (stop_rc != core.err.ok) return stop_rc;
    stop_rc = sendIdle(1);
    if (stop_rc != core.err.ok) return stop_rc;
    return waitNotBusy();
}

pub fn ra8_sdmmc_spi_write_blocks(lba: u32, buf: ?[*]const u8, count: u32) u16 {
    const src = buf orelse {
        ra8_log_emit_error(tag, "buf is null");
        return core.err.null_ptr;
    };
    if (!getState().initialized) return core.err.invalid_state;
    if (count == 0) return core.err.ok;
    if (!core.multiBlockInRange(getState().capacity_blocks, lba, count)) {
        return core.err.out_of_range;
    }
    if (count == 1) return ra8_sdmmc_spi_write_block(lba, src);

    var code = csAssert();
    if (code != core.err.ok) {
        logError("cs assert", code);
        return code;
    }
    // Pre-erase hint (ACMD23): best-effort -- ignore the response so a card
    // that does not implement it still streams correctly below.
    var acmd_r1: u8 = 0;
    _ = sendAcmd(core.cmd.acmd_set_wr_blk_erase_count, count, &acmd_r1);
    var r1: u8 = 0;
    code = sendCommand(core.cmd.write_multi_block, lbaArg(lba), &r1);
    if (code != core.err.ok or r1 != 0) {
        _ = csRelease();
        return if (code != core.err.ok) code else core.err.protocol_error;
    }
    const result = writeMultiStream(src[0 .. @as(usize, count) * core.block_size], count);
    _ = csRelease();
    return result;
}

// Erase and queries

pub fn ra8_sdmmc_spi_erase_blocks(lba: u32, count: u32) u16 {
    if (!getState().initialized) return core.err.invalid_state;
    if (count == 0) return core.err.invalid_arg;
    if (!core.multiBlockInRange(getState().capacity_blocks, lba, count)) {
        return core.err.out_of_range;
    }
    // Probe: erase only the FIRST block and read it back. The SD post-erase
    // value is card-dependent (0x00 on some, 0xFF on others), and the SCR
    // DATA_STAT_AFTER_ERASE bit's polarity is unreliable in practice, so
    // measure it. A non-zero read-back means this card erases to ones:
    // report "not supported" so the caller writes zeros -- and skip erasing
    // the rest, which would be wasted work.
    var code = eraseRange(lba, 1);
    if (code != core.err.ok) return code;

    var block: [core.block_size]u8 = @splat(0);
    code = ra8_sdmmc_spi_read_block(lba, &block);
    if (code != core.err.ok) return code;
    if (!core.erasedToZero(&block)) return core.err.not_supported;

    // The card erases to zero: erase the remaining range in one operation.
    if (count > 1) {
        code = eraseRange(lba + 1, count - 1);
        if (code != core.err.ok) return code;
    }
    return core.err.ok;
}

pub fn ra8_sdmmc_spi_get_capacity(out_blocks: ?*u32) u16 {
    const out = out_blocks orelse {
        ra8_log_emit_error(tag, "out_blocks is null");
        return core.err.null_ptr;
    };
    if (!getState().initialized) return core.err.invalid_state;
    out.* = getState().capacity_blocks;
    return core.err.ok;
}

pub fn ra8_sdmmc_spi_get_card_type(out_type: ?*u8) u16 {
    const out = out_type orelse {
        ra8_log_emit_error(tag, "out_type is null");
        return core.err.null_ptr;
    };
    if (!getState().initialized) return core.err.invalid_state;
    out.* = getState().card_type;
    return core.err.ok;
}

// fw_fs backend adapter

fn fsReadBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) u16 {
    _ = ctx;
    const dst = buf orelse return core.err.null_ptr;
    if (!core.fsLbaFits(lba)) return core.err.out_of_range;
    return ra8_sdmmc_spi_read_blocks(@truncate(lba), dst, count);
}

fn fsWriteBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) u16 {
    _ = ctx;
    const src = buf orelse return core.err.null_ptr;
    if (!core.fsLbaFits(lba)) return core.err.out_of_range;
    return ra8_sdmmc_spi_write_blocks(@truncate(lba), src, count);
}

fn fsEraseBlock(ctx: ?*anyopaque, lba: u64, count: u64) u16 {
    _ = ctx;
    if (!core.fsLbaFits(lba) or !core.fsLbaFits(count)) return core.err.out_of_range;
    return ra8_sdmmc_spi_erase_blocks(@truncate(lba), @truncate(count));
}

fn fsGetCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) u16 {
    _ = ctx;
    const count_out = block_count orelse return core.err.null_ptr;
    const size_out = block_size orelse return core.err.null_ptr;
    if (!getState().initialized) return core.err.invalid_state;
    count_out.* = getState().capacity_blocks;
    size_out.* = core.block_size;
    return core.err.ok;
}

pub fn ra8_sdmmc_spi_bind_fs_backend(out_backend: ?*FsBackend) u16 {
    const out = out_backend orelse {
        ra8_log_emit_error(tag, "out_backend is null");
        return core.err.null_ptr;
    };
    if (!getState().initialized) return core.err.invalid_state;
    out.read_block = &fsReadBlock;
    out.write_block = &fsWriteBlock;
    out.get_capacity = &fsGetCapacity;
    out.erase_blocks = &fsEraseBlock;
    out.ctx = null;
    return core.err.ok;
}

test "sdmmc_validate_transport keeps null_ptr before invalid_arg order" {
    const testing = std.testing;
    try testing.expectEqual(core.err.null_ptr, core.validateTransport(null));

    var t = Transport{
        .set_clock = mockSetClock,
        .cs = mockCs,
        .xfer = mockXfer,
        .ctx = null,
    };
    try testing.expectEqual(core.err.ok, core.validateTransport(&t));
    t.xfer = null;
    try testing.expectEqual(core.err.invalid_arg, core.validateTransport(&t));
}

const MockSpi = struct {
    const err_transport: u16 = 0x204;
    rx_script: []const u8 = &.{},
    rx_pos: usize = 0,
    tx_log: [64]u8 = @splat(0),
    tx_len: usize = 0,
    cs_log: [16]bool = @splat(false),
    cs_len: usize = 0,
    xfer_calls: u32 = 0,
    bytes_clocked: u32 = 0,
    fail_xfer_after: ?u32 = null,
    fail_cs_on_call: ?u32 = null,
    cs_calls: u32 = 0,

    fn bind(self: *MockSpi) void {
        sdmmc_state = .{
            .transport = .{
                .set_clock = mockSetClock,
                .cs = mockCs,
                .xfer = mockXfer,
                .ctx = self,
            },
        };
    }
};

fn mockSetClock(_: ?*anyopaque, _: u32) u16 {
    return core.err.ok;
}

fn mockCs(ctx: ?*anyopaque, asserted: bool) u16 {
    const m: *MockSpi = @ptrCast(@alignCast(ctx.?));
    m.cs_calls += 1;
    if (m.fail_cs_on_call) |n| {
        if (m.cs_calls == n) return MockSpi.err_transport;
    }
    if (m.cs_len < m.cs_log.len) {
        m.cs_log[m.cs_len] = asserted;
        m.cs_len += 1;
    }
    return core.err.ok;
}

fn mockXfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
    const m: *MockSpi = @ptrCast(@alignCast(ctx.?));
    if (m.fail_xfer_after) |limit| {
        if (m.xfer_calls >= limit) return MockSpi.err_transport;
    }
    m.xfer_calls += 1;
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        const out_b: u8 = if (tx) |tp| tp[i] else core.token.idle;
        if (m.tx_len < m.tx_log.len) {
            m.tx_log[m.tx_len] = out_b;
            m.tx_len += 1;
        }
        const in_b: u8 = if (m.rx_pos < m.rx_script.len) blk: {
            const b = m.rx_script[m.rx_pos];
            m.rx_pos += 1;
            break :blk b;
        } else core.token.idle;
        if (rx) |rp| rp[i] = in_b;
        m.bytes_clocked += 1;
    }
    return core.err.ok;
}

test "sdmmc_xfer_one handles normal, null-rx, and transport error" {
    const testing = std.testing;
    var m = MockSpi{ .rx_script = &.{0x5A} };
    m.bind();

    var rx: u8 = 0;
    try testing.expectEqual(core.err.ok, xferOne(0xA5, @ptrCast(&rx)));
    try testing.expectEqual(@as(u8, 0x5A), rx);
    try testing.expectEqual(@as(usize, 1), m.tx_len);
    try testing.expectEqual(@as(u8, 0xA5), m.tx_log[0]);

    m = MockSpi{};
    m.bind();
    try testing.expectEqual(core.err.ok, xferOne(0x00, null));
    try testing.expectEqual(@as(u32, 1), m.bytes_clocked);

    m = MockSpi{ .fail_xfer_after = 0 };
    m.bind();
    rx = 0xEE;
    try testing.expectEqual(MockSpi.err_transport, xferOne(0x01, @ptrCast(&rx)));
    try testing.expectEqual(@as(u8, 0xEE), rx);
}

test "sdmmc_send_idle and cs_assert/cs_release clock expected bytes" {
    const testing = std.testing;
    var m = MockSpi{};
    m.bind();
    try testing.expectEqual(core.err.ok, sendIdle(10));
    try testing.expectEqual(@as(u32, 10), m.bytes_clocked);
    for (m.tx_log[0..10]) |byte| try testing.expectEqual(core.token.idle, byte);

    m = MockSpi{};
    m.bind();
    try testing.expectEqual(core.err.ok, sendIdle(0));
    try testing.expectEqual(@as(u32, 0), m.xfer_calls);

    m = MockSpi{};
    m.bind();
    try testing.expectEqual(core.err.ok, csAssert());
    try testing.expectEqual(@as(usize, 1), m.cs_len);
    try testing.expect(m.cs_log[0]);
    try testing.expectEqual(@as(u32, 1), m.bytes_clocked);

    m = MockSpi{};
    m.bind();
    try testing.expectEqual(core.err.ok, csRelease());
    try testing.expectEqual(@as(usize, 1), m.cs_len);
    try testing.expect(!m.cs_log[0]);
    try testing.expectEqual(@as(u32, 1), m.bytes_clocked);

    m = MockSpi{ .fail_cs_on_call = 1 };
    m.bind();
    try testing.expectEqual(MockSpi.err_transport, csAssert());
    try testing.expectEqual(@as(u32, 0), m.bytes_clocked);
}

test "sdmmc_spi command framing, acmd prefix, and stop stuff-byte discard" {
    const testing = std.testing;
    const idle = core.token.idle;

    var m = MockSpi{ .rx_script = &.{ idle, idle, idle, idle, idle, idle, 0xFF, 0x01 } };
    m.bind();
    var r1: u8 = 0;
    try testing.expectEqual(core.err.ok, sendCommand(0x40, 0, &r1));
    try testing.expectEqual(@as(u8, 0x01), r1);
    try testing.expectEqual(@as(u8, 0x40), m.tx_log[0]);
    try testing.expectEqual(@as(u8, 0x95), m.tx_log[5]);

    m = MockSpi{};
    m.bind();
    try testing.expectEqual(core.err.hw_timeout, sendCommand(0x51, 0, &r1));
    try testing.expectEqual(@as(u32, 6 + 16), m.bytes_clocked);

    m = MockSpi{ .rx_script = &.{ idle, idle, idle, idle, idle, idle, 0x00 } };
    m.bind();
    try testing.expectEqual(core.err.ok, sendCommand(0x50, 0, null));

    m = MockSpi{ .rx_script = &.{
        idle, idle, idle, idle, idle, idle, 0x01,
        idle, idle, idle, idle, idle, idle, 0x00,
    } };
    m.bind();
    r1 = 0xFF;
    try testing.expectEqual(core.err.ok, sendAcmd(0x69, 0x4000_0000, &r1));
    try testing.expectEqual(@as(u8, 0x00), r1);
    try testing.expectEqual(@as(u8, 0x77), m.tx_log[0]);
    try testing.expectEqual(@as(u8, 0x69), m.tx_log[7]);

    m = MockSpi{ .rx_script = &.{ idle, idle, idle, idle, idle, idle, 0x7F, 0x00 } };
    m.bind();
    r1 = 0xFF;
    try testing.expectEqual(core.err.ok, sendStopTransmission(&r1));
    try testing.expectEqual(@as(u8, 0x00), r1);
    try testing.expectEqual(@as(u8, 0x4C), m.tx_log[0]);
}

test "sdmmc_wait_data_token and busy waits honor bounds and tokens" {
    const testing = std.testing;
    const idle = core.token.idle;

    var m = MockSpi{ .rx_script = &.{ idle, idle, 0xFE } };
    m.bind();
    try testing.expectEqual(core.err.ok, waitDataToken());
    try testing.expectEqual(@as(u32, 3), m.bytes_clocked);

    m = MockSpi{ .rx_script = &.{0xFC}, .fail_xfer_after = 4 };
    m.bind();
    try testing.expectEqual(MockSpi.err_transport, waitDataToken());

    m = MockSpi{ .rx_script = &.{ 0x00, 0x00, 0x00 } };
    m.bind();
    try testing.expectEqual(core.err.hw_timeout, waitNotBusyBounded(2));
    try testing.expectEqual(@as(u32, 2), m.bytes_clocked);

    m = MockSpi{ .rx_script = &.{ 0x00, 0x00, idle } };
    m.bind();
    try testing.expectEqual(core.err.ok, waitNotBusy());
    try testing.expectEqual(@as(u32, 3), m.bytes_clocked);
}

const sd_fake = struct {
    const abi = @import("sdmmc_spi.zig");
    const test_fw_core = @import("fw_core");
    const test_ra8_hal = @import("ra8_hal");

    pub const err_ok: u16 = 0;
    pub const err_invalid_arg: u16 = 0x103;
    pub const err_hw_init_failed: u16 = 0x201;
    pub const err_hw_timeout: u16 = 0x203;
    pub const err_protocol_error: u16 = 0x406;
    pub const err_null_ptr: u16 = 0x504;
    pub const err_transport: u16 = 0x204;

    pub const idle: u8 = 0xFF;

    /// A fake SD card. `rx_script` is consumed one byte per clocked byte; once it
    /// runs out the bus reads back idle, which is what a real card does between
    /// responses.
    pub const Card = struct {
        rx_script: []const u8 = &.{},
        rx_pos: usize = 0,
        tx_log: std.ArrayList(u8) = .empty,
        cs_log: std.ArrayList(bool) = .empty,
        clock_log: std.ArrayList(u32) = .empty,
        xfer_calls: u32 = 0,
        bytes_clocked: u32 = 0,
        fail_xfer_after: ?u32 = null,
        fail_bulk_reads: bool = false,
        /// Refuse the one 512-byte bulk WRITE the payload path attempts, so the
        /// per-byte fallback the C carried is reachable.
        fail_bulk_512: bool = false,
        bulk_512_refusals: u32 = 0,
        fail_cs_on_call: ?u32 = null,
        cs_calls: u32 = 0,
        allocator: std.mem.Allocator,

        /// Responder mode: instead of a flat script, the card answers whatever
        /// command frame it is given, which is what makes the identification
        /// tests independent of how many idle bytes the driver clocks first.
        respond: bool = false,
        /// Big enough for a whole CMD18 answer: R1 plus two blocks of
        /// token + 512 payload bytes + CRC16.
        queue: [1200]u8 = undefined,
        queue_len: usize = 0,
        queue_pos: usize = 0,
        cmd0_r1: u8 = 0x01,
        cmd8_r1: u8 = 0x01,
        cmd8_echo: u32 = 0x0000_01AA,
        ocr: u32 = 0xC0FF_8000,
        cmd9_r1: u8 = 0x00,
        cmd16_r1: u8 = 0x00,
        csd: [16]u8 = blk: {
            var c: [16]u8 = @splat(0);
            c[0] = 0x40;
            c[8] = 0x1D;
            c[9] = 0xFF;
            break :blk c;
        },
        acmd41_ready_on: u32 = 2,
        acmd41_calls: u32 = 0,
        last_acmd41_arg: u32 = 0xFFFF_FFFF,
        answers_r1: bool = true,

        /// Data-phase knobs for the block I/O paths.
        data_fill: u8 = 0x5A,
        corrupt_read_crc: bool = false,
        stream_blocks: u32 = 2,
        write_response: u8 = 0x05,
        /// Write data-phase tracking: after a data-start token the card counts
        /// the 512 payload bytes plus the two CRC bytes, then answers with the
        /// data-response token followed by a not-busy byte.
        wr_active: bool = false,
        wr_count: u32 = 0,
        wr_blocks_seen: u32 = 0,

        pub fn init(allocator: std.mem.Allocator) Card {
            installHooks();
            return .{ .allocator = allocator };
        }

        pub fn deinit(self: *Card) void {
            self.tx_log.deinit(self.allocator);
            self.cs_log.deinit(self.allocator);
            self.clock_log.deinit(self.allocator);
        }

        fn next(self: *Card) u8 {
            if (self.queue_pos < self.queue_len) {
                const byte = self.queue[self.queue_pos];
                self.queue_pos += 1;
                return byte;
            }
            if (self.rx_pos < self.rx_script.len) {
                const byte = self.rx_script[self.rx_pos];
                self.rx_pos += 1;
                return byte;
            }
            return idle;
        }

        fn enqueue(self: *Card, bytes: []const u8) void {
            self.queue_len = 0;
            self.queue_pos = 0;
            for (bytes) |b| {
                self.queue[self.queue_len] = b;
                self.queue_len += 1;
            }
        }

        fn beWord(word: u32) [4]u8 {
            return .{
                @truncate(word >> 24),
                @truncate(word >> 16),
                @truncate(word >> 8),
                @truncate(word),
            };
        }

        /// Answer one six-byte command frame the way a card in SPI mode does:
        /// the frame bytes themselves read back idle, then the response tokens
        /// follow on the next clocked bytes.
        fn onFrame(self: *Card, frame: []const u8) void {
            const command = frame[0];
            const arg: u32 = (@as(u32, frame[1]) << 24) | (@as(u32, frame[2]) << 16) |
                (@as(u32, frame[3]) << 8) | @as(u32, frame[4]);
            if (!self.answers_r1) {
                self.enqueue(&.{});
                return;
            }
            var buf: [32]u8 = undefined;
            var n: usize = 0;
            switch (command) {
                0x40 => { // CMD0 GO_IDLE_STATE
                    buf[n] = self.cmd0_r1;
                    n += 1;
                },
                0x48 => { // CMD8 SEND_IF_COND
                    buf[n] = self.cmd8_r1;
                    n += 1;
                    if ((self.cmd8_r1 & 0x04) == 0) {
                        for (beWord(self.cmd8_echo)) |b| {
                            buf[n] = b;
                            n += 1;
                        }
                    }
                },
                0x77 => { // CMD55 APP_CMD
                    buf[n] = 0x01;
                    n += 1;
                },
                0x69 => { // ACMD41 SD_SEND_OP_COND
                    self.acmd41_calls += 1;
                    self.last_acmd41_arg = arg;
                    const ready = self.acmd41_ready_on != 0 and
                        self.acmd41_calls >= self.acmd41_ready_on;
                    buf[n] = if (ready) 0x00 else 0x01;
                    n += 1;
                },
                0x7A => { // CMD58 READ_OCR
                    buf[n] = 0x00;
                    n += 1;
                    for (beWord(self.ocr)) |b| {
                        buf[n] = b;
                        n += 1;
                    }
                },
                0x49 => { // CMD9 SEND_CSD
                    buf[n] = self.cmd9_r1;
                    n += 1;
                    if (self.cmd9_r1 == 0) {
                        buf[n] = 0xFE;
                        n += 1;
                        for (self.csd) |b| {
                            buf[n] = b;
                            n += 1;
                        }
                        buf[n] = 0x12;
                        n += 1;
                        buf[n] = 0x34;
                        n += 1;
                    }
                },
                0x50 => { // CMD16 SET_BLOCKLEN
                    buf[n] = self.cmd16_r1;
                    n += 1;
                },
                0x51 => { // CMD17 READ_SINGLE_BLOCK
                    buf[n] = 0x00;
                    n += 1;
                    var wide: [1200]u8 = undefined;
                    @memcpy(wide[0..n], buf[0..n]);
                    const end = self.appendReadBlock(&wide, n);
                    self.enqueue(wide[0..end]);
                    return;
                },
                0x52 => { // CMD18 READ_MULTIPLE_BLOCK
                    var wide: [1200]u8 = undefined;
                    wide[0] = 0x00; // R1
                    var end: usize = 1;
                    var block: u32 = 0;
                    while (block < self.stream_blocks) : (block += 1) {
                        end = self.appendReadBlock(&wide, end);
                    }
                    self.enqueue(wide[0..end]);
                    return;
                },
                0x4C => { // CMD12 STOP_TRANSMISSION
                    buf[n] = 0x7F; // stuff byte, then the real R1
                    n += 1;
                    buf[n] = 0x00;
                    n += 1;
                },
                else => {
                    buf[n] = 0x00;
                    n += 1;
                },
            }
            self.enqueue(buf[0..n]);
        }

        /// Append one read data block (token, payload, CRC16) to `buf`.
        fn appendReadBlock(self: *Card, buf: []u8, at: usize) usize {
            var n = at;
            buf[n] = 0xFE;
            n += 1;
            const payload: [512]u8 = @splat(self.data_fill);
            @memcpy(buf[n .. n + 512], &payload);
            n += 512;
            var crc = abi.ra8_sdmmc_spi_crc16(&payload, 512);
            if (self.corrupt_read_crc) crc ^= 0xFFFF;
            buf[n] = @truncate(crc >> 8);
            n += 1;
            buf[n] = @truncate(crc);
            n += 1;
            return n;
        }

        /// Track the write data phase: a data-start token opens it, and once the
        /// 512 payload bytes and the two CRC bytes have gone by, the card queues
        /// its data-response token plus a not-busy byte.
        fn onWriteByte(self: *Card, byte: u8) void {
            if (!self.wr_active) {
                if (byte == 0xFE or byte == 0xFC) {
                    self.wr_active = true;
                    self.wr_count = 0;
                }
                return;
            }
            self.wr_count += 1;
            if (self.wr_count < 514) return;
            self.wr_active = false;
            self.wr_blocks_seen += 1;
            self.enqueue(&.{ self.write_response, idle });
        }
    };

    var g_card: ?*Card = null;

    pub fn cardSetClock(_: ?*anyopaque, hz: u32) u16 {
        const card = g_card.?;
        card.clock_log.append(card.allocator, hz) catch return err_transport;
        return err_ok;
    }

    pub fn cardCs(_: ?*anyopaque, asserted: bool) u16 {
        const card = g_card.?;
        card.cs_calls += 1;
        if (card.fail_cs_on_call) |n| {
            if (card.cs_calls == n) return err_transport;
        }
        card.cs_log.append(card.allocator, asserted) catch return err_transport;
        return err_ok;
    }

    pub fn cardXfer(_: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
        const card = g_card.?;
        card.xfer_calls += 1;
        if (card.fail_bulk_reads and tx == null) return err_transport;
        if (card.fail_bulk_512 and tx != null and len == 512) {
            card.bulk_512_refusals += 1;
            return err_transport;
        }
        if (card.fail_xfer_after) |limit| {
            if (card.xfer_calls > limit) return err_transport;
        }
        var i: u32 = 0;
        while (i < len) : (i += 1) {
            const out: u8 = if (tx) |t| t[i] else idle;
            card.tx_log.append(card.allocator, out) catch return err_transport;
            const in = card.next();
            if (rx) |r| r[i] = in;
            card.bytes_clocked += 1;
            card.onWriteByte(out);
        }
        if (card.respond and tx != null and len == 6) {
            card.onFrame(tx.?[0..6]);
        }
        return err_ok;
    }

    pub fn bind(card: *Card) void {
        g_card = card;
        abi.sdmmc_state = .{};
        abi.sdmmc_state.transport = .{
            .set_clock = cardSetClock,
            .cs = cardCs,
            .xfer = cardXfer,
            .ctx = null,
        };
    }

    pub fn bindResponder(card: *Card) void {
        card.respond = true;
        bind(card);
    }

    // The archive logs through ra8_log, so the test binary supplies the sink.
    pub var last_tag: [*:0]const u8 = "";
    pub var last_message: [*:0]const u8 = "";
    pub var last_value: u32 = 0;
    pub var log_lines: u32 = 0;

    fn mockLogEmitError(log_tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
        if (log_tag) |t| last_tag = t;
        if (message) |m| last_message = m;
        log_lines += 1;
    }

    fn mockLogEmitErrorVal(log_tag: ?[*:0]const u8, _: ?[*:0]const u8, value: u32) void {
        if (log_tag) |t| last_tag = t;
        last_value = value;
        log_lines += 1;
    }

    /// The HAL the SCI transport factory drives. The archive references these
    /// six symbols and the production link resolves them out of `ra8_core_hal`;
    /// here the test binary supplies them so the factory's routing order, its
    /// first-failure behaviour and all three shims are actually observable.
    pub const Hal = struct {
        routed: [8][2]u32 = undefined,
        routed_len: usize = 0,
        route_fail_on: ?usize = null,
        output_init: ?[2]u32 = null,
        output_init_fail: bool = false,
        sci_init_channel: ?u8 = null,
        sci_init_cfg: ?abi.SciSpiCfg = null,
        sci_init_fail: bool = false,
        set_clock_calls: [8][3]u32 = undefined,
        set_clock_len: usize = 0,
        gpio_writes: [8][2]u32 = undefined,
        gpio_writes_len: usize = 0,
        xfer_channel: ?u8 = null,
        xfer_len: u32 = 0,
    };

    pub var g_hal: Hal = .{};

    pub const err_hal: u16 = 0x205;

    fn mockPfsRoutePeripheral(pin: u16, sel: u8, owner: ?[*:0]const u8) u16 {
        _ = owner;
        if (g_hal.route_fail_on) |n| {
            if (g_hal.routed_len == n) return err_hal;
        }
        g_hal.routed[g_hal.routed_len] = .{ pin, sel };
        g_hal.routed_len += 1;
        return err_ok;
    }

    /// The pin vtable the factory resolves. Its rows record exactly what the
    /// GPIO fakes used to, so the driver suite still asserts on `output_init`
    /// and `gpio_writes`.
    fn pinOutputInit(ctx: ?*anyopaque, pin: u16, init_level: u8) u16 {
        _ = ctx;
        if (g_hal.output_init_fail) return err_hal;
        g_hal.output_init = .{ pin, init_level };
        return err_ok;
    }

    fn pinWrite(ctx: ?*anyopaque, pin: u16, lvl: u8) u16 {
        _ = ctx;
        g_hal.gpio_writes[g_hal.gpio_writes_len] = .{ pin, lvl };
        g_hal.gpio_writes_len += 1;
        return err_ok;
    }

    fn pinInputInit(ctx: ?*anyopaque, pin: u16, pull: u8) u16 {
        _ = .{ ctx, pin, pull };
        return err_ok;
    }

    fn pinRead(ctx: ?*anyopaque, pin: u16, out_lvl: ?*u8) u16 {
        _ = .{ ctx, pin };
        if (out_lvl) |p| p.* = 0;
        return err_ok;
    }

    fn pinToggle(ctx: ?*anyopaque, pin: u16) u16 {
        _ = .{ ctx, pin };
        return err_ok;
    }

    fn pinRelease(ctx: ?*anyopaque, pin: u16) u16 {
        _ = .{ ctx, pin };
        return err_ok;
    }

    const g_pin_interface: PinInterface = .{
        .output_init = pinOutputInit,
        .input_init = pinInputInit,
        .write = pinWrite,
        .read = pinRead,
        .toggle = pinToggle,
        .release = pinRelease,
        .ctx = null,
    };

    fn mockPinInterfaceDefault() *const anyopaque {
        return &g_pin_interface;
    }

    fn mockSciSpiInit(channel: u8, cfg_raw: ?*const anyopaque) u16 {
        const cfg: ?*const abi.SciSpiCfg = if (cfg_raw) |p| @ptrCast(@alignCast(p)) else null;
        if (g_hal.sci_init_fail) return err_hal;
        g_hal.sci_init_channel = channel;
        if (cfg) |c| g_hal.sci_init_cfg = c.*;
        return err_ok;
    }

    fn mockSciSpiSetClock(channel: u8, baud_hz: u32, pclk_hz: u32) u16 {
        g_hal.set_clock_calls[g_hal.set_clock_len] = .{ channel, baud_hz, pclk_hz };
        g_hal.set_clock_len += 1;
        return err_ok;
    }

    fn mockSciSpiXfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
        _ = tx;
        _ = rx;
        g_hal.xfer_channel = channel;
        g_hal.xfer_len = len;
        return err_ok;
    }

    pub fn installHooks() void {
        test_fw_core.log.on_error = mockLogEmitError;
        test_fw_core.log.on_error_val = mockLogEmitErrorVal;
        test_ra8_hal.abi.on_pfs_route_peripheral = mockPfsRoutePeripheral;
        test_ra8_hal.abi.on_pin_interface_default = mockPinInterfaceDefault;
        test_ra8_hal.abi.on_sci_spi_init = mockSciSpiInit;
        test_ra8_hal.abi.on_sci_spi_set_clock = mockSciSpiSetClock;
        test_ra8_hal.abi.on_sci_spi_xfer = mockSciSpiXfer;
    }

    pub fn resetHal() void {
        installHooks();
        g_hal = .{};
    }
};

test {
    _ = abi_tests;
}

const abi_tests = struct {
    const abi = @import("sdmmc_spi.zig");
    const testing = std.testing;
    const fake = sd_fake;

    const Card = fake.Card;
    const bind = fake.bind;
    const idle = fake.idle;
    const err_ok = fake.err_ok;
    const err_invalid_arg = fake.err_invalid_arg;
    const err_hw_init_failed = fake.err_hw_init_failed;
    const err_hw_timeout = fake.err_hw_timeout;
    const err_protocol_error = fake.err_protocol_error;
    const err_null_ptr = fake.err_null_ptr;
    const err_transport = fake.err_transport;
    const bindResponder = fake.bindResponder;
    const cardSetClock = fake.cardSetClock;
    const cardCs = fake.cardCs;
    const cardXfer = fake.cardXfer;

    test "crc7 and crc16 are reachable through the C ABI" {
        const frame = [_]u8{ 0x40, 0, 0, 0, 0 };
        try testing.expectEqual(@as(u8, 0x4A), abi.ra8_sdmmc_spi_crc7(&frame, 5));
        const data = "123456789";
        try testing.expectEqual(@as(u16, 0x31C3), abi.ra8_sdmmc_spi_crc16(data.ptr, data.len));
        try testing.expectEqual(@as(u8, 0), abi.ra8_sdmmc_spi_crc7(null, 5));
        try testing.expectEqual(@as(u16, 0), abi.ra8_sdmmc_spi_crc16(null, 5));
    }

    test "run_init_sequence identifies an SDHC card and publishes its capacity" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        bindResponder(&card);

        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        try testing.expectEqual(
            @as(u8, @backingInt(abi.CardType.sdhc)),
            abi.sdmmc_state.card_type,
        );
        try testing.expectEqual(@as(u32, 7680 * 1024), abi.sdmmc_state.capacity_blocks);
        // The sequence never publishes initialized itself; the I/O half does.
        try testing.expect(!abi.sdmmc_state.initialized);
        // ACMD41 for a v2 card carries the HCS bit.
        try testing.expectEqual(@as(u32, 0x4000_0000), card.last_acmd41_arg);
    }

    test "run_init_sequence wakes the card, opens with CMD0 and ends with CS released" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        bindResponder(&card);

        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        // The wake sequence is a CS release followed by ten idle bytes, so the
        // first command byte on the bus is CMD0 at index 11.
        try testing.expect(!card.cs_log.items[0]);
        try testing.expectEqual(@as(u8, 0x40), card.tx_log.items[11]);
        try testing.expect(!card.cs_log.items[card.cs_log.items.len - 1]);
    }

    test "a card whose CMD0 answer is not idle-state is retried then refused" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.cmd0_r1 = 0x05;
        bindResponder(&card);

        try testing.expectEqual(err_protocol_error, abi.sdmmc_run_init_sequence());
        // Four recovery attempts, each moving CS more than once.
        try testing.expect(card.cs_calls > 8);
    }

    test "a card that never answers R1 at all times out" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.answers_r1 = false;
        bindResponder(&card);
        try testing.expectEqual(err_hw_timeout, abi.sdmmc_run_init_sequence());
    }

    test "run_init_sequence answers protocol_error on a mismatched CMD8 echo" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.cmd8_echo = 0x0000_01AB;
        bindResponder(&card);
        try testing.expectEqual(err_protocol_error, abi.sdmmc_run_init_sequence());
    }

    test "a v1 card that rejects CMD8 skips the OCR read and drops the HCS bit" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.cmd8_r1 = 0x05; // illegal command: this is a v1.x card
        bindResponder(&card);

        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        try testing.expectEqual(@as(u32, 0), card.last_acmd41_arg);
        try testing.expectEqual(
            @as(u8, @backingInt(abi.CardType.sdv1)),
            abi.sdmmc_state.card_type,
        );
    }

    test "a v2 card with CCS clear classifies as standard capacity" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.ocr = 0x8000_0000; // busy bit only, no CCS
        bindResponder(&card);

        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        try testing.expectEqual(
            @as(u8, @backingInt(abi.CardType.sdv2)),
            abi.sdmmc_state.card_type,
        );
    }

    test "ACMD41 is retried until the idle bit clears" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.acmd41_ready_on = 5;
        bindResponder(&card);

        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        try testing.expectEqual(@as(u32, 5), card.acmd41_calls);
    }

    test "a card that stays busy through the ACMD41 budget fails init" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.acmd41_ready_on = 0; // never ready
        bindResponder(&card);

        try testing.expectEqual(err_hw_init_failed, abi.sdmmc_run_init_sequence());
        try testing.expectEqual(@as(u32, 1000), card.acmd41_calls);
    }

    test "run_init_sequence rejects a CSD that decodes to zero blocks" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.csd = @splat(0);
        bindResponder(&card);

        try testing.expectEqual(err_protocol_error, abi.sdmmc_run_init_sequence());
        try testing.expectEqual(@as(u32, 0), abi.sdmmc_state.capacity_blocks);
    }

    test "a non-zero CMD9 response byte is a protocol error, not a capacity" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.cmd9_r1 = 0x04;
        bindResponder(&card);
        try testing.expectEqual(err_protocol_error, abi.sdmmc_run_init_sequence());
    }

    test "a non-zero CMD16 response byte refuses the card after CSD decoding" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.cmd16_r1 = 0x40;
        bindResponder(&card);
        try testing.expectEqual(err_protocol_error, abi.sdmmc_run_init_sequence());
        // The capacity is only published once SET_BLOCKLEN succeeds.
        try testing.expectEqual(@as(u32, 0), abi.sdmmc_state.capacity_blocks);
    }

    test "a CSD v1 card publishes the mult/blocklen capacity" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.cmd8_r1 = 0x05;
        var csd: [16]u8 = @splat(0);
        csd[5] = 0x09;
        csd[6] = 0x03;
        csd[7] = 0xA5;
        csd[8] = 0xC0;
        csd[9] = 0x03;
        csd[10] = 0x80;
        card.csd = csd;
        bindResponder(&card);

        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        try testing.expect(abi.sdmmc_state.capacity_blocks > 0);
    }

    test "the R3/R7 tail falls back to byte-at-a-time when the bulk read fails" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.fail_bulk_reads = true; // every tx == null transfer is refused
        bindResponder(&card);

        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        try testing.expectEqual(
            @as(u8, @backingInt(abi.CardType.sdhc)),
            abi.sdmmc_state.card_type,
        );
    }

    test "the state object survives a rebind with a fresh transport" {
        var first = Card.init(testing.allocator);
        defer first.deinit();
        bindResponder(&first);
        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        const first_bytes = first.bytes_clocked;
        try testing.expect(first_bytes > 0);

        var second = Card.init(testing.allocator);
        defer second.deinit();
        bindResponder(&second);
        try testing.expectEqual(err_ok, abi.sdmmc_run_init_sequence());
        try testing.expect(second.bytes_clocked > 0);
        try testing.expectEqual(first_bytes, first.bytes_clocked);
    }

    test "only CMD9 and CMD16 failures log, and they log under the SDSPI tag" {
        fake.log_lines = 0;

        // A probe that fails before CMD9 logs nothing at all.
        var first = Card.init(testing.allocator);
        defer first.deinit();
        first.answers_r1 = false;
        first.respond = true;
        bind(&first);
        _ = abi.sdmmc_run_init_sequence();
        try testing.expectEqual(@as(u32, 0), fake.log_lines);

        // A CSD that decodes to zero blocks logs the message then the code.
        var second = Card.init(testing.allocator);
        defer second.deinit();
        second.csd = @splat(0);
        second.respond = true;
        bind(&second);
        _ = abi.sdmmc_run_init_sequence();
        try testing.expectEqual(@as(u32, 2), fake.log_lines);
        try testing.expectEqualStrings("SDSPI", std.mem.span(fake.last_tag));
        try testing.expectEqual(@as(u32, err_protocol_error), fake.last_value);

        // A SET_BLOCKLEN refusal logs its own message under the same tag.
        var third = Card.init(testing.allocator);
        defer third.deinit();
        third.cmd16_r1 = 0x40;
        third.respond = true;
        bind(&third);
        fake.log_lines = 0;
        _ = abi.sdmmc_run_init_sequence();
        try testing.expectEqual(@as(u32, 2), fake.log_lines);
        try testing.expectEqualStrings("SDSPI", std.mem.span(fake.last_tag));
    }
};

test {
    _ = driver_tests;
}

const driver_tests = struct {
    const abi = @import("sdmmc_spi.zig");
    const testing = std.testing;
    const fake = sd_fake;

    const Card = fake.Card;
    const bind = fake.bind;
    const idle = fake.idle;
    const err_ok = fake.err_ok;
    const err_invalid_arg = fake.err_invalid_arg;
    const err_hw_init_failed = fake.err_hw_init_failed;
    const err_hw_timeout = fake.err_hw_timeout;
    const err_protocol_error = fake.err_protocol_error;
    const err_null_ptr = fake.err_null_ptr;
    const err_transport = fake.err_transport;
    const err_hal = fake.err_hal;

    const err_invalid_state: u16 = 0x104;
    const err_not_supported: u16 = 0x107;
    const err_out_of_range: u16 = 0x208;
    const err_crc_mismatch: u16 = 0x405;

    const pins: abi.SciPins = .{ .sck = 0x0102, .cipo = 0x0103, .copi = 0x0104, .cs = 0x0105 };

    /// Bring the driver up as initialised without running the identification
    /// sequence: the read/write/erase paths only read `capacity_blocks` and
    /// `card_type`, so setting them directly keeps each test to one subject.
    fn openWith(card: *Card, card_type: abi.CardType, capacity: u32) void {
        bind(card);
        abi.sdmmc_state.card_type = @backingInt(card_type);
        abi.sdmmc_state.capacity_blocks = capacity;
        abi.sdmmc_state.initialized = true;
    }

    test "the factory routes all three signal pins then claims CS high" {
        fake.resetHal();
        var transport: abi.Transport = .{};
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_transport_sci(3, 60_000_000, &pins, &transport));

        try testing.expectEqual(@as(usize, 3), fake.g_hal.routed_len);
        try testing.expectEqual(@as(u32, pins.sck), fake.g_hal.routed[0][0]);
        try testing.expectEqual(@as(u32, pins.cipo), fake.g_hal.routed[1][0]);
        try testing.expectEqual(@as(u32, pins.copi), fake.g_hal.routed[2][0]);
        for (fake.g_hal.routed[0..3]) |entry| try testing.expectEqual(@as(u32, 0x04), entry[1]);

        // CS is a plain GPIO output, parked high (deselected).
        try testing.expectEqual([2]u32{ pins.cs, 1 }, fake.g_hal.output_init.?);

        // The channel comes up at the mandatory init clock, mode 0, MSB first.
        try testing.expectEqual(@as(u8, 3), fake.g_hal.sci_init_channel.?);
        const cfg = fake.g_hal.sci_init_cfg.?;
        try testing.expectEqual(@as(u32, 400_000), cfg.baud_hz);
        try testing.expectEqual(@as(u32, 60_000_000), cfg.pclk_hz);
        try testing.expectEqual(@as(u8, 0), cfg.mode);
        try testing.expect(!cfg.lsb_first);

        try testing.expect(transport.set_clock != null);
        try testing.expect(transport.cs != null);
        try testing.expect(transport.xfer != null);
        try testing.expect(transport.ctx != null);
    }

    test "the factory guards its pointers then the PCLKA rate" {
        fake.resetHal();
        var transport: abi.Transport = .{};
        try testing.expectEqual(
            err_null_ptr,
            abi.ra8_sdmmc_spi_transport_sci(0, 60_000_000, null, &transport),
        );
        try testing.expectEqual(
            err_null_ptr,
            abi.ra8_sdmmc_spi_transport_sci(0, 60_000_000, &pins, null),
        );
        try testing.expectEqual(
            err_invalid_arg,
            abi.ra8_sdmmc_spi_transport_sci(0, 0, &pins, &transport),
        );
        // A refused argument never touches the HAL.
        try testing.expectEqual(@as(usize, 0), fake.g_hal.routed_len);
    }

    test "the factory stops at the first pin that will not route" {
        fake.resetHal();
        fake.g_hal.route_fail_on = 1; // CIPO refuses.
        var transport: abi.Transport = .{};
        try testing.expectEqual(
            err_hal,
            abi.ra8_sdmmc_spi_transport_sci(0, 60_000_000, &pins, &transport),
        );
        try testing.expectEqual(@as(usize, 1), fake.g_hal.routed_len);
        try testing.expect(fake.g_hal.output_init == null);
        try testing.expect(fake.g_hal.sci_init_channel == null);
        // The out descriptor is left untouched on the failure path.
        try testing.expect(transport.xfer == null);
    }

    test "the factory propagates a CS claim failure and an SCI bring-up failure" {
        var transport: abi.Transport = .{};
        fake.resetHal();
        fake.g_hal.output_init_fail = true;
        try testing.expectEqual(
            err_hal,
            abi.ra8_sdmmc_spi_transport_sci(0, 60_000_000, &pins, &transport),
        );
        try testing.expect(fake.g_hal.sci_init_channel == null);

        fake.resetHal();
        fake.g_hal.sci_init_fail = true;
        try testing.expectEqual(
            err_hal,
            abi.ra8_sdmmc_spi_transport_sci(0, 60_000_000, &pins, &transport),
        );
        try testing.expectEqual(@as(usize, 3), fake.g_hal.routed_len);
    }

    test "the factory's shims reach the SCI channel and the CS pin" {
        fake.resetHal();
        var transport: abi.Transport = .{};
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_transport_sci(7, 48_000_000, &pins, &transport));

        try testing.expectEqual(err_ok, transport.set_clock.?(transport.ctx, 25_000_000));
        try testing.expectEqual([3]u32{ 7, 25_000_000, 48_000_000 }, fake.g_hal.set_clock_calls[0]);

        // Active-low select: asserted drives the pin low.
        try testing.expectEqual(err_ok, transport.cs.?(transport.ctx, true));
        try testing.expectEqual(err_ok, transport.cs.?(transport.ctx, false));
        try testing.expectEqual([2]u32{ pins.cs, 0 }, fake.g_hal.gpio_writes[0]);
        try testing.expectEqual([2]u32{ pins.cs, 1 }, fake.g_hal.gpio_writes[1]);

        var byte: u8 = 0xAA;
        try testing.expectEqual(err_ok, transport.xfer.?(transport.ctx, @ptrCast(&byte), null, 1));
        try testing.expectEqual(@as(u8, 7), fake.g_hal.xfer_channel.?);
        try testing.expectEqual(@as(u32, 1), fake.g_hal.xfer_len);
    }

    test "every factory shim refuses a null bus context" {
        fake.resetHal();
        var transport: abi.Transport = .{};
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_transport_sci(0, 60_000_000, &pins, &transport));
        try testing.expectEqual(err_null_ptr, transport.set_clock.?(null, 400_000));
        try testing.expectEqual(err_null_ptr, transport.cs.?(null, true));
        try testing.expectEqual(err_null_ptr, transport.xfer.?(null, null, null, 1));
    }

    test "init runs the identification sequence between the two clock changes" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        bind(&card);
        const transport = abi.sdmmc_state.transport;

        abi.sdmmc_state = .{};
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_init(&transport));
        try testing.expect(abi.sdmmc_state.initialized);

        // First the 400 kHz floor, last the 25 MHz data clock.
        try testing.expect(card.clock_log.items.len >= 2);
        try testing.expectEqual(@as(u32, 400_000), card.clock_log.items[0]);
        try testing.expectEqual(
            @as(u32, 25_000_000),
            card.clock_log.items[card.clock_log.items.len - 1],
        );
    }

    test "init refuses a second open and a transport with a missing callback" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        bind(&card);
        const transport = abi.sdmmc_state.transport;

        try testing.expectEqual(err_null_ptr, abi.ra8_sdmmc_spi_init(null));
        var holed = transport;
        holed.xfer = null;
        try testing.expectEqual(err_invalid_arg, abi.ra8_sdmmc_spi_init(&holed));

        abi.sdmmc_state = .{};
        abi.sdmmc_state.transport = transport;
        abi.sdmmc_state.initialized = true;
        try testing.expectEqual(err_invalid_state, abi.ra8_sdmmc_spi_init(&transport));
    }

    test "deinit closes the handle and clears the probe results" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        openWith(&card, .sdhc, 1024);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_deinit());
        try testing.expect(!abi.sdmmc_state.initialized);
        try testing.expectEqual(@as(u32, 0), abi.sdmmc_state.capacity_blocks);
        try testing.expectEqual(
            @backingInt(abi.CardType.unknown),
            abi.sdmmc_state.card_type,
        );
    }

    test "the queries publish capacity and card type only while open" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        openWith(&card, .sdhc, 4096);

        var blocks: u32 = 0;
        var kind: u8 = 0xFF;
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_get_capacity(&blocks));
        try testing.expectEqual(@as(u32, 4096), blocks);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_get_card_type(&kind));
        try testing.expectEqual(@backingInt(abi.CardType.sdhc), kind);

        try testing.expectEqual(err_null_ptr, abi.ra8_sdmmc_spi_get_capacity(null));
        try testing.expectEqual(err_null_ptr, abi.ra8_sdmmc_spi_get_card_type(null));

        abi.sdmmc_state.initialized = false;
        try testing.expectEqual(err_invalid_state, abi.ra8_sdmmc_spi_get_capacity(&blocks));
        try testing.expectEqual(err_invalid_state, abi.ra8_sdmmc_spi_get_card_type(&kind));
    }

    test "read_block clocks a block out and checks its CRC" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        card.data_fill = 0x5A;
        openWith(&card, .sdhc, 8);

        var block: [512]u8 = @splat(0);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_read_block(3, &block));
        for (block) |byte| try testing.expectEqual(@as(u8, 0x5A), byte);
        // CS was asserted and released exactly once.
        try testing.expectEqual(@as(usize, 2), card.cs_log.items.len);
        try testing.expect(card.cs_log.items[0]);
        try testing.expect(!card.cs_log.items[1]);
        // Bulk 512-byte payload transfer keeps SPI xfer calls tiny (<< 512).
        try testing.expect(card.xfer_calls < 32);
    }

    test "read_block falls back to per-byte exchange when a bulk read is refused" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        card.data_fill = 0xA5;
        card.fail_bulk_reads = true;
        openWith(&card, .sdhc, 8);

        var block: [512]u8 = @splat(0);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_read_block(2, &block));
        for (block) |byte| try testing.expectEqual(@as(u8, 0xA5), byte);
        try testing.expect(card.xfer_calls > 512);
    }

    test "read_block reports a CRC mismatch when the trailer disagrees" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        card.corrupt_read_crc = true;
        openWith(&card, .sdhc, 8);

        var block: [512]u8 = @splat(0);
        try testing.expectEqual(err_crc_mismatch, abi.ra8_sdmmc_spi_read_block(0, &block));
        // CS is still released on the error path.
        try testing.expect(!card.cs_log.items[card.cs_log.items.len - 1]);
    }

    test "read_block guards the buffer, the handle and the card bounds" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        var block: [512]u8 = @splat(0);
        openWith(&card, .sdhc, 8);

        try testing.expectEqual(err_null_ptr, abi.ra8_sdmmc_spi_read_block(0, null));
        try testing.expectEqual(err_out_of_range, abi.ra8_sdmmc_spi_read_block(8, &block));
        abi.sdmmc_state.initialized = false;
        try testing.expectEqual(err_invalid_state, abi.ra8_sdmmc_spi_read_block(0, &block));
    }

    /// Find the argument of the first `command` frame in the transmit log.
    fn frameArg(tx_log: []const u8, command: u8) ?u32 {
        if (tx_log.len < 6) return null;
        var i: usize = 0;
        while (i + 5 < tx_log.len) : (i += 1) {
            if (tx_log[i] != command) continue;
            return (@as(u32, tx_log[i + 1]) << 24) | (@as(u32, tx_log[i + 2]) << 16) |
                (@as(u32, tx_log[i + 3]) << 8) | @as(u32, tx_log[i + 4]);
        }
        return null;
    }

    test "read_block addresses a byte-addressed card in bytes" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        openWith(&card, .sdv1, 8);

        var block: [512]u8 = @splat(0);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_read_block(2, &block));
        // The CMD17 frame carries the byte offset 2 * 512 == 0x400.
        try testing.expectEqual(@as(u32, 0x400), frameArg(card.tx_log.items, 0x51).?);
    }

    test "read_block addresses a block-addressed card in blocks" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        openWith(&card, .sdhc, 8);

        var block: [512]u8 = @splat(0);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_read_block(2, &block));
        try testing.expectEqual(@as(u32, 2), frameArg(card.tx_log.items, 0x51).?);
    }

    test "read_blocks of zero blocks is a no-op and of one block takes CMD17" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        openWith(&card, .sdhc, 8);

        var block: [512]u8 = @splat(0);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_read_blocks(0, &block, 0));
        try testing.expectEqual(@as(u32, 0), card.xfer_calls);

        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_read_blocks(1, &block, 1));
        // CMD18 must never appear on the single-block path.
        try testing.expect(frameArg(card.tx_log.items, 0x52) == null);
        try testing.expect(frameArg(card.tx_log.items, 0x51) != null);
    }

    test "read_blocks refuses a run that leaves the card" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        openWith(&card, .sdhc, 8);
        var buf: [1024]u8 = @splat(0);
        try testing.expectEqual(err_out_of_range, abi.ra8_sdmmc_spi_read_blocks(7, &buf, 2));
        try testing.expectEqual(err_out_of_range, abi.ra8_sdmmc_spi_read_blocks(8, &buf, 1));
        try testing.expectEqual(err_null_ptr, abi.ra8_sdmmc_spi_read_blocks(0, null, 2));
    }

    test "read_blocks streams two blocks under one CMD18 and stops the stream" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        card.data_fill = 0x41;
        card.stream_blocks = 2;
        openWith(&card, .sdhc, 8);

        var buf: [1024]u8 = @splat(0);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_read_blocks(0, &buf, 2));
        for (buf) |byte| try testing.expectEqual(@as(u8, 0x41), byte);

        // One CMD18 for the run, and CMD12 to leave the data state.
        try testing.expect(frameArg(card.tx_log.items, 0x52) != null);
        try testing.expect(frameArg(card.tx_log.items, 0x4C) != null);
        // CS was held across the whole stream: one assert, one release.
        try testing.expectEqual(@as(usize, 2), card.cs_log.items.len);
    }

    test "write_block sends CMD24, the payload and its CRC, then waits out the program" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        openWith(&card, .sdhc, 8);

        const payload: [512]u8 = @splat(0x7E);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_write_block(1, &payload));
        try testing.expectEqual(@as(u32, 1), card.wr_blocks_seen);
        try testing.expectEqual(@as(u32, 1), frameArg(card.tx_log.items, 0x58).?);

        // The single-block start token is followed by the payload and the true
        // CRC16 over it, high byte first.
        const crc = abi.ra8_sdmmc_spi_crc16(&payload, 512);
        const tx_log = card.tx_log.items;
        var saw_token = false;
        for (0..tx_log.len) |i| {
            if (tx_log[i] == 0xFE and i + 514 < tx_log.len) {
                try testing.expectEqual(@as(u8, @truncate(crc >> 8)), tx_log[i + 513]);
                try testing.expectEqual(@as(u8, @truncate(crc)), tx_log[i + 514]);
                saw_token = true;
                break;
            }
        }
        try testing.expect(saw_token);
    }

    test "write_block treats a rejected data response as a protocol error" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        card.write_response = 0x0B; // CRC-error verdict
        openWith(&card, .sdhc, 8);

        const payload: [512]u8 = @splat(0);
        try testing.expectEqual(err_protocol_error, abi.ra8_sdmmc_spi_write_block(0, &payload));
        try testing.expect(!card.cs_log.items[card.cs_log.items.len - 1]);
    }

    test "write_block guards the buffer, the handle and the card bounds" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        const payload: [512]u8 = @splat(0);
        openWith(&card, .sdhc, 8);
        try testing.expectEqual(err_null_ptr, abi.ra8_sdmmc_spi_write_block(0, null));
        try testing.expectEqual(err_out_of_range, abi.ra8_sdmmc_spi_write_block(8, &payload));
        abi.sdmmc_state.initialized = false;
        try testing.expectEqual(err_invalid_state, abi.ra8_sdmmc_spi_write_block(0, &payload));
    }

    test "write_blocks of zero is a no-op, of one takes CMD24, of many takes CMD25" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        openWith(&card, .sdhc, 8);

        const payload: [1024]u8 = @splat(0x10);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_write_blocks(0, &payload, 0));
        try testing.expectEqual(@as(u32, 0), card.xfer_calls);
        try testing.expectEqual(err_out_of_range, abi.ra8_sdmmc_spi_write_blocks(7, &payload, 2));
        try testing.expectEqual(err_null_ptr, abi.ra8_sdmmc_spi_write_blocks(0, null, 2));

        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_write_blocks(0, &payload, 1));
        try testing.expect(frameArg(card.tx_log.items, 0x58) != null);
        try testing.expect(frameArg(card.tx_log.items, 0x59) == null);
    }

    test "write_blocks hints ACMD23 then streams both blocks under one CMD25" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        openWith(&card, .sdhc, 8);

        const payload: [1024]u8 = @splat(0x21);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_write_blocks(0, &payload, 2));
        try testing.expectEqual(@as(u32, 2), card.wr_blocks_seen);

        // ACMD23 carries the block count as its hint, then one CMD25 for the run.
        try testing.expectEqual(@as(u32, 2), frameArg(card.tx_log.items, 0x57).?);
        try testing.expect(frameArg(card.tx_log.items, 0x59) != null);

        var multi_tokens: u32 = 0;
        var saw_stop_tran = false;
        for (card.tx_log.items) |byte| {
            if (byte == 0xFC) multi_tokens += 1;
            if (byte == 0xFD) saw_stop_tran = true;
        }
        try testing.expectEqual(@as(u32, 2), multi_tokens);
        try testing.expect(saw_stop_tran);
    }

    test "write falls back to per-byte exchange when a bulk write is refused" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        card.fail_bulk_512 = true;
        openWith(&card, .sdhc, 8);

        const payload: [512]u8 = @splat(0x44);
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_write_block(0, &payload));
        try testing.expectEqual(@as(u32, 1), card.bulk_512_refusals);
        // Every payload byte still reached the bus, one exchange at a time.
        var matches: u32 = 0;
        for (card.tx_log.items) |byte| {
            if (byte == 0x44) matches += 1;
        }
        try testing.expectEqual(@as(u32, 512), matches);
    }

    test "erase_blocks probes one block and refuses a card that erases to ones" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        card.data_fill = 0xFF; // post-erase value is ones on this card
        openWith(&card, .sdhc, 8);

        try testing.expectEqual(err_not_supported, abi.ra8_sdmmc_spi_erase_blocks(0, 4));
        // The probe erased exactly ONE block: CMD32 ran with the first LBA and
        // CMD33 with the same one, never the end of the whole range.
        try testing.expectEqual(@as(u32, 0), frameArg(card.tx_log.items, 0x60).?);
        try testing.expectEqual(@as(u32, 0), frameArg(card.tx_log.items, 0x61).?);
    }

    test "erase_blocks erases the remaining range once the probe reads back zero" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        card.respond = true;
        card.data_fill = 0x00; // this card erases to zero
        openWith(&card, .sdhc, 8);

        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_erase_blocks(0, 4));
        // Two erase transactions: the one-block probe, then blocks 1..3.
        var cmd38_count: u32 = 0;
        const tx_log = card.tx_log.items;
        for (0..tx_log.len) |i| {
            if (i + 5 < tx_log.len and tx_log[i] == 0x66) cmd38_count += 1;
        }
        try testing.expect(cmd38_count >= 2);
    }

    test "erase_blocks guards the handle, a zero count and the card bounds" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        openWith(&card, .sdhc, 8);
        try testing.expectEqual(err_invalid_arg, abi.ra8_sdmmc_spi_erase_blocks(0, 0));
        try testing.expectEqual(err_out_of_range, abi.ra8_sdmmc_spi_erase_blocks(7, 2));
        abi.sdmmc_state.initialized = false;
        try testing.expectEqual(err_invalid_state, abi.ra8_sdmmc_spi_erase_blocks(0, 1));
    }

    test "bind_fs_backend fills every operation and a null cookie" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        openWith(&card, .sdhc, 8);

        var backend: abi.FsBackend = .{};
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_bind_fs_backend(&backend));
        try testing.expect(backend.read_block != null);
        try testing.expect(backend.write_block != null);
        try testing.expect(backend.get_capacity != null);
        try testing.expect(backend.erase_blocks != null);
        try testing.expect(backend.ctx == null);

        try testing.expectEqual(err_null_ptr, abi.ra8_sdmmc_spi_bind_fs_backend(null));
        abi.sdmmc_state.initialized = false;
        try testing.expectEqual(err_invalid_state, abi.ra8_sdmmc_spi_bind_fs_backend(&backend));
    }

    test "the fs shims publish geometry and refuse a 64-bit lba" {
        var card = Card.init(testing.allocator);
        defer card.deinit();
        openWith(&card, .sdhc, 2048);

        var backend: abi.FsBackend = .{};
        try testing.expectEqual(err_ok, abi.ra8_sdmmc_spi_bind_fs_backend(&backend));

        var count: u64 = 0;
        var size: u32 = 0;
        try testing.expectEqual(err_ok, backend.get_capacity.?(null, &count, &size));
        try testing.expectEqual(@as(u64, 2048), count);
        try testing.expectEqual(@as(u32, 512), size);
        try testing.expectEqual(err_null_ptr, backend.get_capacity.?(null, null, &size));
        try testing.expectEqual(err_null_ptr, backend.get_capacity.?(null, &count, null));

        var block: [512]u8 = @splat(0);
        try testing.expectEqual(err_null_ptr, backend.read_block.?(null, 0, 1, null));
        try testing.expectEqual(err_null_ptr, backend.write_block.?(null, 0, 1, null));
        try testing.expectEqual(
            err_out_of_range,
            backend.read_block.?(null, 0x1_0000_0000, 1, &block),
        );
        try testing.expectEqual(
            err_out_of_range,
            backend.write_block.?(null, 0x1_0000_0000, 1, &block),
        );
        try testing.expectEqual(err_out_of_range, backend.erase_blocks.?(null, 0x1_0000_0000, 1));
        try testing.expectEqual(err_out_of_range, backend.erase_blocks.?(null, 0, 0x1_0000_0000));
    }
};
