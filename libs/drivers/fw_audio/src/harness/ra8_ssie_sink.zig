//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding zero-heap RA8 `SSIE` (I2S/TDM) + `DMAC` ping-pong playback
//! `AudioSink` (`RA8FW-2694`).
//!
//! Binds directly to `ra8_hal` (`ra8_hal.ssie` + `ra8_hal.dmac` channels 0..15)
//! via a zero-dependency comptime structural adapter (`HwOps.bindRa8Hal`) so
//! `fw_audio` stays free of circular package dependencies while driving real
//! RA8D2/RA8P1 `SSIE0`/`SSIE1` and `DMAC0`/`DMAC1` hardware registers.
//!
//! Features:
//! - Ping-pong 32-bit word DMA buffers owned by the caller (zero heap).
//! - 16-bit PCM (`packed_s16` and `slot32`), 24-bit PCM (`pcm_s24le` packed
//!   3-byte & 24-in-32 `pcm_s32le`, left- or right-aligned), 32-bit PCM,
//!   I2S stereo + 4/6/8-channel TDM, and DoP v1.1 / native DSD framing.
//! - Deterministic underrun zero-fill with hardware SSIE mute and automatic
//!   recovery when audio resumes.
//! - Sample-rate and dual-oscillator clock-family (`44.1 kHz` vs `48 kHz`)
//!   switching hooks sequenced strictly while SSIE & DMA are muted and stopped.

const std = @import("std");
const sink_mod = @import("sink.zig");

const err = sink_mod.err;
const AudioSink = sink_mod.AudioSink;
const ra8_audio_sink_ops = sink_mod.ra8_audio_sink_ops;
const SampleFormat = sink_mod.SampleFormat;
const StreamSpec = sink_mod.StreamSpec;
const SinkCapabilities = sink_mod.SinkCapabilities;
const SinkStats = sink_mod.SinkStats;

// Canonical RA8 SSIE + DMAC hardware constants (HUM Ch 17 & Ch 43).
pub const ssie0_base_addr: usize = 0x4025_D000;
pub const ssie_channel_stride: usize = 0x100;
pub const ssie_off_ssiftdr: usize = 0x18;
pub const ssie_channel_count: u8 = 2;
pub const ssie_fifo_words: u32 = 32;
pub const ssie_default_tx_threshold: u8 = 15;
pub const ssie_dir_tx: u8 = 2;
pub const ssie_err_mask_all: u32 = 0x3C00_0000;
pub const ssie_evt_tx_under: u8 = 0x08;
pub const ssie_evt_tx_over: u8 = 0x10;

pub const dmac_channel_count: u8 = 16;
pub const dmac_width_word: u8 = 2;

/// DoP v1.1 alternating marker bytes placed in bits [23:16] of each 24-bit frame.
pub const dop_marker_even: u8 = 0x05;
pub const dop_marker_odd: u8 = 0xFA;

/// SSIE `SSICR.DWL` field encodings (HUM Table 43.2).
pub const SsieDwl = struct {
    pub const bits_8: u8 = 0;
    pub const bits_16: u8 = 1;
    pub const bits_18: u8 = 2;
    pub const bits_20: u8 = 3;
    pub const bits_22: u8 = 4;
    pub const bits_24: u8 = 5;
    pub const bits_32: u8 = 6;
};

/// SSIE `SSICR.SWL` field encodings (HUM Table 43.2).
pub const SsieSwl = struct {
    pub const bits_8: u8 = 0;
    pub const bits_16: u8 = 1;
    pub const bits_24: u8 = 2;
    pub const bits_32: u8 = 3;
};

/// SSIE `ra8_hal.ssie.Cfg.format` encodings (`internal/ssie.zig:decodeFormat`).
pub const SsieFormat = struct {
    pub const i2s: u8 = 0;
    pub const monaural: u8 = 3;
    pub const tdm_4: u8 = 4;
    pub const tdm_6: u8 = 5;
    pub const tdm_8: u8 = 6;
};

/// ABI-identical mirror of `ra8_hal.ssie.Cfg`.
pub const SsieCfg = extern struct {
    role: u8 = 1,
    format: u8 = SsieFormat.i2s,
    data_word: u8 = SsieDwl.bits_24,
    system_word: u8 = SsieSwl.bits_32,
    bclk_div: u8 = 2,
    use_gpt_clk: bool = false,
    long_frame: bool = false,
    bckp_rising: bool = false,
    lrckp_low: bool = false,
    spdp_high: bool = false,
    byte_swap: bool = false,
    lr_continue: bool = false,
    bck_idle_stop: bool = false,
    enable_aucke: bool = true,
    tx_threshold: u8 = ssie_default_tx_threshold,
    rx_threshold: u8 = 0,
};

/// ABI-identical mirror of `ra8_hal.ssie.Status`.
pub const SsieStatus = extern struct {
    ssisr: u32 = 0,
    ssifsr: u32 = 0,
    rx_count: u8 = 0,
    tx_count: u8 = 0,
    rx_full: bool = false,
    tx_empty: bool = false,
    idle: bool = false,
    @"error": bool = false,
    events: u8 = 0,
};

/// ABI-identical 20-byte mirror of `ra8_dmac_config_t` / `ra8_hal.dmac.Config`.
pub const DmacConfig = extern struct {
    src: u32 = 0,
    dst: u32 = 0,
    count: u16 = 0,
    width: u8 = dmac_width_word,
    src_inc: bool = true,
    dst_inc: bool = false,
    mode: u8 = 0,
    block_count: u16 = 0,
    repeat_area: u8 = 0,
    irq_each: bool = false,
    enable_dtie: bool = true,
};

comptime {
    if (@sizeOf(DmacConfig) != 20 or @offsetOf(DmacConfig, "block_count") != 14) {
        @compileError("DmacConfig must match ra8_dmac_config_t layout");
    }
}

/// DMAC completion callback signature matching `ra8_hal.dmac.CallbackFn`.
pub const DmacCallbackFn = *const fn (?*anyopaque, u8) void;

/// Dual audio oscillator families matching Rev 1.1 clock hardware.
pub const ClockFamily = enum(u8) {
    /// 45.1584 MHz oscillator (`1024 * 44.1 kHz`): 44.1..352.8 kHz PCM & DSD/DoP.
    family_44k1 = 0,
    /// 49.152 MHz oscillator (`1024 * 48 kHz`): 8..384 kHz 48k-family PCM.
    family_48k = 1,

    pub const mclk_44k1_hz: u32 = 45_158_400;
    pub const mclk_48k_hz: u32 = 49_152_000;

    pub fn mclkHz(self: ClockFamily) u32 {
        return switch (self) {
            .family_44k1 => mclk_44k1_hz,
            .family_48k => mclk_48k_hz,
        };
    }

    pub fn fromSampleRateHz(rate_hz: u32) ?ClockFamily {
        return switch (rate_hz) {
            11_025, 22_050, 44_100, 88_200, 176_400, 352_800 => .family_44k1,
            8_000, 12_000, 16_000, 24_000, 32_000, 48_000, 96_000, 192_000, 384_000 => .family_48k,
            else => null,
        };
    }
};

/// Compute RA8 SSIE `SSICR.CKDV` divider code for `mclk_hz / bclk_hz` (HUM 43.2.1).
pub fn ssieBclkDivCode(mclk_hz: u32, bclk_hz: u32) ?u8 {
    if (bclk_hz == 0 or mclk_hz < bclk_hz or (mclk_hz % bclk_hz) != 0) return null;
    return switch (mclk_hz / bclk_hz) {
        1 => 0,
        2 => 1,
        4 => 2,
        8 => 3,
        16 => 4,
        32 => 5,
        64 => 6,
        128 => 7,
        6 => 8,
        12 => 9,
        24 => 10,
        48 => 11,
        96 => 12,
        else => null,
    };
}

/// Alignment of 24-bit PCM or DoP payloads inside 32-bit SSIE TX words.
pub const WordAlignment = enum(u8) {
    /// 24-bit sample occupies bits `[31:8]` (standard I2S 32-bit slot for ES9039Q2M).
    left_aligned = 0,
    /// Sign-extended 24-bit sample occupies bits `[23:0]`.
    right_aligned = 1,
};

/// Word packing for 16-bit PCM streams sent to `SSIFTDR`.
pub const PackingMode = enum(u8) {
    /// One 32-bit SSIE word per channel (`s16` placed in upper 16 bits for 32-bit I2S slots).
    slot32 = 0,
    /// Two 16-bit channel samples packed into one 32-bit `SSIFTDR` word (16-bit I2S slots).
    packed_s16 = 1,
};

/// Transport mode for the SSIE serial audio link.
pub const StreamMode = enum(u8) {
    pcm = 0,
    dop = 1,
    dsd_native = 2,
};

/// Ping-pong DMA half-buffer lifecycle state.
pub const HalfState = enum(u8) {
    empty = 0,
    filling = 1,
    ready = 2,
    active = 3,
};

/// Optional hooks invoked during sample-rate and clock-family transitions while
/// SSIE & DMAC are guaranteed muted and stopped.
pub const ClockSwitchHooks = struct {
    ctx: ?*anyopaque = null,
    /// Called after SSIE mute & DMA stop, before oscillator/SSIE reconfiguration.
    on_pre_rate_switch: ?*const fn (?*anyopaque, u32, ClockFamily) bool = null,
    /// Called to switch the audio oscillator family (`44.1 kHz` vs `48 kHz`) and MCLK tree.
    on_select_clock_family: ?*const fn (?*anyopaque, ClockFamily, u32) bool = null,
    /// Called after SSIE re-init completes, before DMA playback resumes.
    on_post_rate_switch: ?*const fn (?*anyopaque, u32, ClockFamily) bool = null,
};

/// Hardware vtable binding `Ra8SsieSink` to `ra8_hal.ssie` + `ra8_hal.dmac`
/// (or a deterministic host test harness).
pub const HwOps = struct {
    ctx: ?*anyopaque = null,
    ssie_init: *const fn (?*anyopaque, u8, *const SsieCfg) u16,
    ssie_deinit: *const fn (?*anyopaque, u8) u16,
    ssie_start: *const fn (?*anyopaque, u8, u8) u16,
    ssie_stop: *const fn (?*anyopaque, u8) u16,
    ssie_mute: *const fn (?*anyopaque, u8, bool) u16,
    ssie_get_status: ?*const fn (?*anyopaque, u8, *SsieStatus) u16 = null,
    ssie_clear_status: ?*const fn (?*anyopaque, u8, u32) u16 = null,
    dmac_start: *const fn (?*anyopaque, u8, *const DmacConfig, u16) u16,
    dmac_stop: *const fn (?*anyopaque, u8) u16,
    dmac_attach_callback: ?*const fn (?*anyopaque, u8, ?DmacCallbackFn, ?*anyopaque) u16 = null,
    dmac_is_active: ?*const fn (?*anyopaque, u8, *bool) u16 = null,

    /// Comptime structural binder for `ra8_hal` (`Hal.ssie` + `Hal.dmac`).
    /// Supports both DMAC0 (channels `0..7`) and DMAC1 (channels `8..15`) directly
    /// through `Hal.dmac.*` with zero intermediate glue.
    pub fn bindRa8Hal(comptime Hal: type) HwOps {
        const Bridge = struct {
            const HalSsieCfg = Hal.ssie.Cfg;
            const HalDmacCfg = blk: {
                const start_fn_info = @typeInfo(@TypeOf(Hal.dmac.start)).@"fn";
                const ptr_opt_info = @typeInfo(start_fn_info.param_types[1].?);
                const ptr_info = switch (ptr_opt_info) {
                    .optional => |opt| @typeInfo(opt.child),
                    .pointer => ptr_opt_info,
                    else => @compileError("Hal.dmac.start second parameter must be a pointer to DMAC Config"),
                };
                break :blk ptr_info.pointer.child;
            };

            fn toHalSsieCfg(cfg: *const SsieCfg) HalSsieCfg {
                return .{
                    .role = cfg.role,
                    .format = cfg.format,
                    .data_word = cfg.data_word,
                    .system_word = cfg.system_word,
                    .bclk_div = cfg.bclk_div,
                    .use_gpt_clk = cfg.use_gpt_clk,
                    .long_frame = cfg.long_frame,
                    .bckp_rising = cfg.bckp_rising,
                    .lrckp_low = cfg.lrckp_low,
                    .spdp_high = cfg.spdp_high,
                    .byte_swap = cfg.byte_swap,
                    .lr_continue = cfg.lr_continue,
                    .bck_idle_stop = cfg.bck_idle_stop,
                    .enable_aucke = cfg.enable_aucke,
                    .tx_threshold = cfg.tx_threshold,
                    .rx_threshold = cfg.rx_threshold,
                };
            }

            fn toHalDmacCfg(cfg: *const DmacConfig) HalDmacCfg {
                return .{
                    .src = cfg.src,
                    .dst = cfg.dst,
                    .count = cfg.count,
                    .width = cfg.width,
                    .src_inc = cfg.src_inc,
                    .dst_inc = cfg.dst_inc,
                    .mode = cfg.mode,
                    .block_count = cfg.block_count,
                    .repeat_area = cfg.repeat_area,
                    .irq_each = cfg.irq_each,
                    .enable_dtie = cfg.enable_dtie,
                };
            }

            fn ssieInit(_: ?*anyopaque, ch: u8, cfg: *const SsieCfg) u16 {
                const hal_cfg = toHalSsieCfg(cfg);
                return Hal.ssie.init(ch, &hal_cfg);
            }

            fn ssieDeinit(_: ?*anyopaque, ch: u8) u16 {
                return Hal.ssie.deinit(ch);
            }

            fn ssieStart(_: ?*anyopaque, ch: u8, dir: u8) u16 {
                return Hal.ssie.start(ch, dir);
            }

            fn ssieStop(_: ?*anyopaque, ch: u8) u16 {
                return Hal.ssie.stop(ch);
            }

            fn ssieMute(_: ?*anyopaque, ch: u8, enable: bool) u16 {
                return Hal.ssie.mute(ch, enable);
            }

            fn ssieGetStatus(_: ?*anyopaque, ch: u8, out: *SsieStatus) u16 {
                var hal_st: Hal.ssie.Status = undefined;
                const rc = Hal.ssie.getStatus(ch, &hal_st);
                if (rc != err.ok) return rc;
                out.* = .{
                    .ssisr = hal_st.ssisr,
                    .ssifsr = hal_st.ssifsr,
                    .rx_count = hal_st.rx_count,
                    .tx_count = hal_st.tx_count,
                    .rx_full = hal_st.rx_full,
                    .tx_empty = hal_st.tx_empty,
                    .idle = hal_st.idle,
                    .@"error" = hal_st.@"error",
                    .events = hal_st.events,
                };
                return err.ok;
            }

            fn ssieClearStatus(_: ?*anyopaque, ch: u8, mask: u32) u16 {
                return Hal.ssie.clearStatus(ch, mask);
            }

            fn dmacStart(_: ?*anyopaque, ch: u8, cfg: *const DmacConfig, trigger: u16) u16 {
                const hal_cfg = toHalDmacCfg(cfg);
                if (trigger != 0 and @hasDecl(Hal.dmac, "startTriggered")) {
                    return Hal.dmac.startTriggered(ch, &hal_cfg, trigger);
                }
                return Hal.dmac.start(ch, &hal_cfg);
            }

            fn dmacStop(_: ?*anyopaque, ch: u8) u16 {
                return Hal.dmac.stop(ch);
            }

            fn dmacAttachCallback(_: ?*anyopaque, ch: u8, cb: ?DmacCallbackFn, ctx: ?*anyopaque) u16 {
                return Hal.dmac.attachCallback(ch, cb, ctx);
            }

            fn dmacIsActive(_: ?*anyopaque, ch: u8, out_active: *bool) u16 {
                return Hal.dmac.isActive(ch, out_active);
            }
        };

        return .{
            .ctx = null,
            .ssie_init = Bridge.ssieInit,
            .ssie_deinit = Bridge.ssieDeinit,
            .ssie_start = Bridge.ssieStart,
            .ssie_stop = Bridge.ssieStop,
            .ssie_mute = Bridge.ssieMute,
            .ssie_get_status = if (@hasDecl(Hal.ssie, "getStatus")) Bridge.ssieGetStatus else null,
            .ssie_clear_status = if (@hasDecl(Hal.ssie, "clearStatus")) Bridge.ssieClearStatus else null,
            .dmac_start = Bridge.dmacStart,
            .dmac_stop = Bridge.dmacStop,
            .dmac_attach_callback = if (@hasDecl(Hal.dmac, "attachCallback")) Bridge.dmacAttachCallback else null,
            .dmac_is_active = if (@hasDecl(Hal.dmac, "isActive")) Bridge.dmacIsActive else null,
        };
    }
};

/// Static hardware & buffer configuration for `Ra8SsieSink`.
pub const Config = struct {
    /// RA8 SSIE channel (`0` = `SSIE0`, `1` = `SSIE1`).
    ssie_channel: u8 = 0,
    /// Unified RA8 DMAC channel (`0..7` = CPU0 DMAC0, `8..15` = CPU1 DMAC1).
    dmac_channel: u8 = 0,
    /// Optional ELC trigger event code for `DELSRn` (`0` = software/untriggered start).
    dmac_trigger_event: u16 = 0,
    /// True for SSIE controller (master) generating BCK/LRCK; false for target mode.
    controller_role: bool = true,
    use_gpt_clk: bool = false,
    enable_aucke: bool = true,
    tx_threshold: u8 = ssie_default_tx_threshold,
    packing: PackingMode = .slot32,
    alignment_24bit: WordAlignment = .left_aligned,
    stream_mode: StreamMode = .pcm,
    /// Assert SSIE hardware mute (`SSICR.MUEN`) whenever a DMA underrun occurs.
    mute_on_underrun: bool = true,
    /// Keep DMA pumping zero-filled silence on underrun so DAC PLL stays locked.
    continuous_clock_on_underrun: bool = true,
    /// Bounded poll iterations in `drain()` when `dmac_is_active` is wired.
    drain_poll_limit: u32 = 100_000,
    /// Optional explicit AUDIO_MCK frequency override in Hz (`0` = derive from `ClockFamily`).
    mclk_hz_override: u32 = 0,
};

/// Returns the physical `SSIFTDR` 32-bit TX FIFO address for `ssie_channel`.
pub fn ssiftdrAddr(ssie_channel: u8) u32 {
    return @intCast(ssie0_base_addr + @as(usize, ssie_channel) * ssie_channel_stride + ssie_off_ssiftdr);
}

/// Pack one DoP v1.1 channel word (8-bit alternating `0x05`/`0xFA` marker + 16 DSD bits).
pub fn packDopWord(marker: u8, dsd_msb: u8, dsd_lsb: u8, alignment: WordAlignment) u32 {
    const raw24: u32 = (@as(u32, marker) << 16) | (@as(u32, dsd_msb) << 8) | @as(u32, dsd_lsb);
    return switch (alignment) {
        .left_aligned => raw24 << 8,
        .right_aligned => raw24,
    };
}

/// Pack one signed 24-bit sample (`bits [23:0]` two's complement) into a 32-bit SSIE word.
pub fn packS24Word(raw24: u32, alignment: WordAlignment) u32 {
    return switch (alignment) {
        .left_aligned => (raw24 & 0x00FF_FFFF) << 8,
        .right_aligned => blk: {
            const signed: i32 = @as(i32, @bitCast((raw24 & 0x00FF_FFFF) << 8)) >> 8;
            break :blk @bitCast(signed);
        },
    };
}

/// Compute `SsieCfg` for a validated `StreamSpec` and `Config`.
pub fn buildSsieCfg(cfg: *const Config, spec: *const StreamSpec) ?SsieCfg {
    if (cfg.ssie_channel >= ssie_channel_count) return null;
    if (cfg.tx_threshold > 0x1F) return null;
    const fmt = SampleFormat.fromByte(spec.format) orelse return null;
    if (fmt == .pcm_f32le) return null;

    const ssie_fmt: u8 = switch (spec.channels) {
        1 => SsieFormat.monaural,
        2 => SsieFormat.i2s,
        4 => SsieFormat.tdm_4,
        6 => SsieFormat.tdm_6,
        8 => SsieFormat.tdm_8,
        else => return null,
    };

    const dwl: u8 = switch (fmt) {
        .pcm_s16le => SsieDwl.bits_16,
        .pcm_s24le => SsieDwl.bits_24,
        .pcm_s32le => if (spec.bit_depth <= 16)
            SsieDwl.bits_16
        else if (spec.bit_depth <= 24)
            SsieDwl.bits_24
        else
            SsieDwl.bits_32,
        .pcm_f32le => return null,
    };

    const swl: u8 = if (fmt == .pcm_s16le and cfg.packing == .packed_s16)
        SsieSwl.bits_16
    else
        SsieSwl.bits_32;

    const slot_bits: u32 = if (swl == SsieSwl.bits_16) 16 else 32;
    const slot_channels: u32 = if (spec.channels == 1) 2 else @as(u32, spec.channels);
    const bclk_hz: u32 = spec.sample_rate_hz * slot_channels * slot_bits;
    const fam = ClockFamily.fromSampleRateHz(spec.sample_rate_hz) orelse .family_48k;
    const mclk_hz: u32 = if (cfg.mclk_hz_override != 0) cfg.mclk_hz_override else fam.mclkHz();
    // Default to CKDV=2 (AUDIO_MCK / 4) if a non-standard host test rate is used.
    const ckdv: u8 = ssieBclkDivCode(mclk_hz, bclk_hz) orelse 2;

    return .{
        .role = if (cfg.controller_role) 1 else 0,
        .format = ssie_fmt,
        .data_word = dwl,
        .system_word = swl,
        .bclk_div = ckdv,
        .use_gpt_clk = cfg.use_gpt_clk,
        .long_frame = false,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = false,
        .bck_idle_stop = false,
        .enable_aucke = cfg.enable_aucke,
        .tx_threshold = cfg.tx_threshold,
        .rx_threshold = 0,
    };
}

/// Zero-heap RA8 `SSIE` + `DMAC` ping-pong playback `AudioSink`.
pub const Ra8SsieSink = struct {
    hw: HwOps,
    cfg: Config,
    buffers: [2][]u32,
    fill_words: [2]usize = .{ 0, 0 },
    half_state: [2]HalfState = .{ .empty, .empty },
    active_half: u1 = 0,
    write_half: u1 = 0,

    spec: StreamSpec = .{},
    active_ssie_cfg: SsieCfg = .{},
    clock_family: ClockFamily = .family_48k,
    clock_hooks: ClockSwitchHooks = .{},

    configured: bool = false,
    dma_running: bool = false,
    paused: bool = false,
    draining: bool = false,
    drained: bool = false,
    hw_muted: bool = true,
    underrun_muted: bool = false,
    dop_marker_phase: u1 = 0,

    stats: SinkStats = .{},
    ping_pong_swaps: u64 = 0,
    underrun_zero_fills: u32 = 0,
    clock_family_switches: u32 = 0,
    dop_frames_written: u64 = 0,
    dma_starts: u64 = 0,
    dma_errors: u32 = 0,

    /// Construct a `Ra8SsieSink` over two caller-owned 32-bit DMA ping-pong buffers.
    pub fn init(hw: HwOps, cfg: Config, ping_buf: []u32, pong_buf: []u32) Ra8SsieSink {
        return .{
            .hw = hw,
            .cfg = cfg,
            .buffers = .{ ping_buf, pong_buf },
        };
    }

    /// Attach optional clock-family & sample-rate transition hooks.
    pub fn setClockHooks(self: *Ra8SsieSink, hooks: ClockSwitchHooks) void {
        self.clock_hooks = hooks;
    }

    /// Select PCM, DoP v1.1, or native DSD transport framing.
    pub fn setStreamMode(self: *Ra8SsieSink, mode: StreamMode) void {
        self.cfg.stream_mode = mode;
        if (mode == .dop) {
            self.dop_marker_phase = 0;
        }
    }

    /// Return a C-ABI `AudioSink` handle backed by this `Ra8SsieSink`.
    pub fn asSink(self: *Ra8SsieSink) AudioSink {
        return .{ .ops = &ra8_ssie_ops, .ctx = @ptrCast(self) };
    }

    pub fn activeClockFamily(self: *const Ra8SsieSink) ClockFamily {
        return self.clock_family;
    }

    pub fn isUnderrunMuted(self: *const Ra8SsieSink) bool {
        return self.underrun_muted;
    }

    /// Directly assert or release SSIE hardware mute (`SSICR.MUEN`).
    pub fn setMute(self: *Ra8SsieSink, muted: bool) bool {
        if (self.cfg.ssie_channel >= ssie_channel_count) return false;
        const rc = self.hw.ssie_mute(self.hw.ctx, self.cfg.ssie_channel, muted);
        if (rc != err.ok) return false;
        self.hw_muted = muted;
        if (!muted) self.underrun_muted = false;
        return true;
    }

    /// Poll SSIE hardware status flags and account for any FIFO TX underrun/overrun.
    pub fn pollHwStatus(self: *Ra8SsieSink) u16 {
        const get_status = self.hw.ssie_get_status orelse return err.ok;
        var st: SsieStatus = .{};
        const rc = get_status(self.hw.ctx, self.cfg.ssie_channel, &st);
        if (rc != err.ok) return rc;
        if ((st.events & ssie_evt_tx_under) != 0) {
            self.stats.underrun_count += 1;
        }
        if ((st.events & ssie_evt_tx_over) != 0) {
            self.stats.overrun_count += 1;
        }
        if (st.@"error") {
            if (self.hw.ssie_clear_status) |clear_fn| {
                _ = clear_fn(self.hw.ctx, self.cfg.ssie_channel, ssie_err_mask_all);
            }
        }
        return err.ok;
    }

    /// DMAC completion trampoline matching `ra8_hal.dmac.CallbackFn`.
    pub fn dmacCallbackTrampoline(ctx: ?*anyopaque, _: u8) void {
        const self = ssieCast(ctx) orelse return;
        self.onDmaComplete();
    }

    /// Ping-pong DMA completion handler (invoked from DMAC ISR or deterministic tests).
    ///
    /// - If the alternate half is `.ready` (and not paused), swaps immediately and
    ///   arms DMAC on it with zero gap, releasing any prior underrun mute.
    /// - If draining and a partial buffer remains, flushes that final buffer; once
    ///   empty, stops DMA and mutes SSIE cleanly.
    /// - Otherwise (producer underrun or paused), zero-fills the completed half,
    ///   asserts SSIE mute if configured, records `underrun_count` /
    ///   `underrun_zero_fills`, and keeps DMA clocking silence when
    ///   `continuous_clock_on_underrun` is enabled so external DAC PLLs stay locked.
    pub fn onDmaComplete(self: *Ra8SsieSink) void {
        if (!self.configured or !self.dma_running) return;

        const completed: u1 = self.active_half;
        const next: u1 = completed ^ 1;
        self.half_state[completed] = .empty;
        self.fill_words[completed] = 0;

        if (!self.paused and self.half_state[next] == .ready and self.fill_words[next] > 0) {
            self.active_half = next;
            self.half_state[next] = .active;
            if (self.write_half == next) {
                self.write_half = completed;
            }
            if (self.underrun_muted) {
                _ = self.setMute(false);
            }
            const rc = self.armDmacHalf(next, self.fill_words[next]);
            if (rc != err.ok) {
                self.dma_errors += 1;
                self.dma_running = false;
                _ = self.setMute(true);
                return;
            }
            self.ping_pong_swaps += 1;
            return;
        }

        if (self.draining) {
            if (!self.paused and self.half_state[next] == .filling and self.fill_words[next] > 0) {
                self.active_half = next;
                self.half_state[next] = .active;
                if (self.write_half == next) {
                    self.write_half = completed;
                }
                const rc = self.armDmacHalf(next, self.fill_words[next]);
                if (rc != err.ok) {
                    self.dma_errors += 1;
                    self.dma_running = false;
                    self.draining = false;
                    _ = self.setMute(true);
                    return;
                }
                self.ping_pong_swaps += 1;
                return;
            }
            // All queued audio has been transmitted.
            _ = self.hw.dmac_stop(self.hw.ctx, self.cfg.dmac_channel);
            _ = self.setMute(true);
            self.dma_running = false;
            self.draining = false;
            self.drained = true;
            return;
        }

        // Underrun or paused: zero-fill completed half deterministically.
        @memset(self.buffers[completed], 0);
        if (!self.paused) {
            self.stats.underrun_count += 1;
            self.underrun_zero_fills += 1;
            if (self.cfg.mute_on_underrun) {
                _ = self.setMute(true);
                self.underrun_muted = true;
            }
        }

        if (self.cfg.continuous_clock_on_underrun and self.buffers[completed].len > 0) {
            self.active_half = completed;
            self.half_state[completed] = .active;
            self.fill_words[completed] = self.buffers[completed].len;
            if (self.write_half == completed) {
                self.write_half = next;
            }
            const rc = self.armDmacHalf(completed, self.buffers[completed].len);
            if (rc != err.ok) {
                self.dma_errors += 1;
                self.dma_running = false;
            }
        } else {
            _ = self.hw.dmac_stop(self.hw.ctx, self.cfg.dmac_channel);
            self.dma_running = false;
        }
    }

    /// Encode stereo DSD byte streams into DoP v1.1 32-bit SSIE words (2 bytes
    /// per channel per stereo carrier frame, alternating `0x05` / `0xFA` markers)
    /// and enqueue them into the ping-pong DMA buffers.
    pub fn writeDopFrames(
        self: *Ra8SsieSink,
        left_dsd: []const u8,
        right_dsd: []const u8,
        out_frames: *u32,
    ) u16 {
        out_frames.* = 0;
        if (!self.configured) return err.not_initialized;
        if (self.paused) return err.invalid_state;
        if (self.spec.channels != 2) return err.not_supported;

        const pair_bytes = @min(left_dsd.len, right_dsd.len);
        const total_frames: u32 = @intCast(pair_bytes / 2);
        if (total_frames == 0) return err.ok;

        self.stats.write_calls += 1;
        self.draining = false;
        self.drained = false;

        var submitted: u32 = 0;
        while (submitted < total_frames) {
            const wh = self.selectWritableHalf() orelse break;
            const buf = self.buffers[wh];
            const rem_words = buf.len - self.fill_words[wh];
            const avail_frames: u32 = @intCast(@min(@as(usize, total_frames - submitted), rem_words / 2));
            if (avail_frames == 0) {
                if (self.fill_words[wh] > 0) {
                    const commit_rc = self.commitHalf(wh);
                    if (commit_rc != err.ok) return commit_rc;
                    continue;
                }
                break;
            }

            self.half_state[wh] = .filling;
            var f: u32 = 0;
            while (f < avail_frames) : (f += 1) {
                const byte_idx: usize = @as(usize, submitted + f) * 2;
                const marker: u8 = if (self.dop_marker_phase == 0) dop_marker_even else dop_marker_odd;
                self.dop_marker_phase ^= 1;

                const l_word = packDopWord(marker, left_dsd[byte_idx], left_dsd[byte_idx + 1], self.cfg.alignment_24bit);
                const r_word = packDopWord(marker, right_dsd[byte_idx], right_dsd[byte_idx + 1], self.cfg.alignment_24bit);
                const pos = self.fill_words[wh];
                buf[pos] = l_word;
                buf[pos + 1] = r_word;
                self.fill_words[wh] = pos + 2;
            }

            submitted += avail_frames;
            self.dop_frames_written += avail_frames;
            self.stats.frames_written += avail_frames;
            self.stats.bytes_written += @as(u64, avail_frames) * 8;

            if (self.fill_words[wh] + 2 > buf.len) {
                const commit_rc = self.commitHalf(wh);
                if (commit_rc != err.ok) return commit_rc;
            }
        }

        if (submitted == 0) {
            self.stats.overrun_count += 1;
            return err.buffer_full;
        }
        out_frames.* = submitted;
        return err.ok;
    }

    /// Convenience entrypoint for `fw_os_audio.DspAudioPipeline` quantized stereo
    /// `[2]i32` output frames (sign-extended 16/24/32-bit PCM).
    pub fn writeStereoI32(self: *Ra8SsieSink, frames: []const [2]i32, bit_depth: u8) usize {
        if (!self.configured or self.paused or frames.len == 0) return 0;
        if (self.spec.channels != 2) return 0;

        self.stats.write_calls += 1;
        self.draining = false;
        self.drained = false;

        const wpf: usize = if (bit_depth <= 16 and self.cfg.packing == .packed_s16) 1 else 2;
        var submitted: usize = 0;

        while (submitted < frames.len) {
            const wh = self.selectWritableHalf() orelse break;
            const buf = self.buffers[wh];
            const rem_words = buf.len - self.fill_words[wh];
            const avail_frames = @min(frames.len - submitted, rem_words / wpf);
            if (avail_frames == 0) {
                if (self.fill_words[wh] > 0) {
                    if (self.commitHalf(wh) != err.ok) break;
                    continue;
                }
                break;
            }

            self.half_state[wh] = .filling;
            var i: usize = 0;
            while (i < avail_frames) : (i += 1) {
                const frame = frames[submitted + i];
                const pos = self.fill_words[wh];
                if (bit_depth <= 16) {
                    const l16: u16 = @bitCast(@as(i16, @truncate(std.math.clamp(frame[0], std.math.minInt(i16), std.math.maxInt(i16)))));
                    const r16: u16 = @bitCast(@as(i16, @truncate(std.math.clamp(frame[1], std.math.minInt(i16), std.math.maxInt(i16)))));
                    if (self.cfg.packing == .packed_s16) {
                        buf[pos] = @as(u32, l16) | (@as(u32, r16) << 16);
                        self.fill_words[wh] = pos + 1;
                    } else {
                        buf[pos] = @as(u32, l16) << 16;
                        buf[pos + 1] = @as(u32, r16) << 16;
                        self.fill_words[wh] = pos + 2;
                    }
                } else if (bit_depth <= 24) {
                    const l_raw: u32 = @bitCast(frame[0]);
                    const r_raw: u32 = @bitCast(frame[1]);
                    buf[pos] = packS24Word(l_raw, self.cfg.alignment_24bit);
                    buf[pos + 1] = packS24Word(r_raw, self.cfg.alignment_24bit);
                    self.fill_words[wh] = pos + 2;
                } else {
                    buf[pos] = @bitCast(frame[0]);
                    buf[pos + 1] = @bitCast(frame[1]);
                    self.fill_words[wh] = pos + 2;
                }
            }

            submitted += avail_frames;
            self.stats.frames_written += avail_frames;
            self.stats.bytes_written += @as(u64, avail_frames) * @as(u64, self.spec.bytesPerFrame());

            if (self.fill_words[wh] + wpf > buf.len) {
                if (self.commitHalf(wh) != err.ok) break;
            }
        }

        if (submitted == 0) {
            self.stats.overrun_count += 1;
        }
        return submitted;
    }

    fn wordsPerFrame(self: *const Ra8SsieSink) usize {
        const fmt = SampleFormat.fromByte(self.spec.format) orelse return 0;
        return switch (fmt) {
            .pcm_s16le => if (self.cfg.packing == .packed_s16)
                (@as(usize, self.spec.channels) + 1) / 2
            else
                @as(usize, self.spec.channels),
            .pcm_s24le, .pcm_s32le => @as(usize, self.spec.channels),
            .pcm_f32le => 0,
        };
    }

    fn selectWritableHalf(self: *Ra8SsieSink) ?u1 {
        const primary = self.write_half;
        if (self.half_state[primary] == .empty or self.half_state[primary] == .filling) {
            return primary;
        }
        const alt = primary ^ 1;
        if (self.half_state[alt] == .empty or self.half_state[alt] == .filling) {
            self.write_half = alt;
            return alt;
        }
        return null;
    }

    fn armDmacHalf(self: *Ra8SsieSink, half: u1, word_count: usize) u16 {
        if (word_count == 0 or word_count > std.math.maxInt(u16)) return err.invalid_size;
        const dma_cfg = DmacConfig{
            .src = @truncate(@intFromPtr(self.buffers[half].ptr)),
            .dst = ssiftdrAddr(self.cfg.ssie_channel),
            .count = @intCast(word_count),
            .width = dmac_width_word,
            .src_inc = true,
            .dst_inc = false,
            .enable_dtie = true,
        };
        const rc = self.hw.dmac_start(self.hw.ctx, self.cfg.dmac_channel, &dma_cfg, self.cfg.dmac_trigger_event);
        if (rc == err.ok) {
            self.dma_starts += 1;
        }
        return rc;
    }

    fn commitHalf(self: *Ra8SsieSink, half: u1) u16 {
        if (self.fill_words[half] == 0) return err.ok;
        if (!self.dma_running) {
            self.active_half = half;
            self.half_state[half] = .active;
            self.write_half = half ^ 1;
            const dmac_rc = self.armDmacHalf(half, self.fill_words[half]);
            if (dmac_rc != err.ok) {
                self.half_state[half] = .ready;
                self.dma_errors += 1;
                return dmac_rc;
            }
            if (!self.paused) {
                const mute_rc = self.hw.ssie_mute(self.hw.ctx, self.cfg.ssie_channel, false);
                if (mute_rc == err.ok) {
                    self.hw_muted = false;
                    self.underrun_muted = false;
                }
            }
            const ssie_rc = self.hw.ssie_start(self.hw.ctx, self.cfg.ssie_channel, ssie_dir_tx);
            if (ssie_rc != err.ok) {
                _ = self.hw.dmac_stop(self.hw.ctx, self.cfg.dmac_channel);
                self.half_state[half] = .ready;
                self.dma_errors += 1;
                return ssie_rc;
            }
            self.dma_running = true;
            return err.ok;
        }

        self.half_state[half] = .ready;
        const other: u1 = half ^ 1;
        if (self.half_state[other] == .empty or self.half_state[other] == .filling) {
            self.write_half = other;
        }
        return err.ok;
    }

    fn resetBuffers(self: *Ra8SsieSink) void {
        @memset(self.buffers[0], 0);
        @memset(self.buffers[1], 0);
        self.fill_words = .{ 0, 0 };
        self.half_state = .{ .empty, .empty };
        self.active_half = 0;
        self.write_half = 0;
        self.draining = false;
    }
};

fn ssieCast(ctx: ?*anyopaque) ?*Ra8SsieSink {
    const raw = ctx orelse return null;
    if (@intFromPtr(raw) % @alignOf(Ra8SsieSink) != 0) return null;
    return @ptrCast(@alignCast(raw));
}

fn ssieConfigure(ctx: ?*anyopaque, spec_ptr: ?*const StreamSpec) u16 {
    const self = ssieCast(ctx) orelse return err.null_ptr;
    const spec = spec_ptr orelse return err.null_ptr;
    const rc = spec.validate();
    if (rc != err.ok) return rc;

    if (self.cfg.ssie_channel >= ssie_channel_count) return err.invalid_arg;
    if (self.cfg.dmac_channel >= dmac_channel_count) return err.invalid_arg;
    if (self.buffers[0].len == 0 or self.buffers[1].len == 0) return err.invalid_size;
    if (self.buffers[0].len > std.math.maxInt(u16) or self.buffers[1].len > std.math.maxInt(u16)) {
        return err.invalid_size;
    }

    const ssie_cfg = buildSsieCfg(&self.cfg, spec) orelse return err.not_supported;
    const new_family = ClockFamily.fromSampleRateHz(spec.sample_rate_hz) orelse .family_48k;
    const rate_changed = self.configured and self.spec.sample_rate_hz != spec.sample_rate_hz;
    const family_changed = !self.configured or self.clock_family != new_family;

    // 1. Always mute SSIE, halt DMAC, and stop SSIE before reconfiguring clocks/format.
    if (self.configured or self.dma_running) {
        _ = self.setMute(true);
        _ = self.hw.dmac_stop(self.hw.ctx, self.cfg.dmac_channel);
        _ = self.hw.ssie_stop(self.hw.ctx, self.cfg.ssie_channel);
        self.dma_running = false;
    }

    // 2. Pre-rate-switch hook (e.g., external DAC mute / soft-mute coordination).
    if (self.clock_hooks.on_pre_rate_switch) |pre_fn| {
        if (!pre_fn(self.clock_hooks.ctx, spec.sample_rate_hz, new_family)) {
            return err.invalid_state;
        }
    }

    // 3. Oscillator / clock-family selection hook (44.1 kHz vs 48 kHz family).
    if (family_changed or rate_changed) {
        if (self.clock_hooks.on_select_clock_family) |clk_fn| {
            if (!clk_fn(self.clock_hooks.ctx, new_family, spec.sample_rate_hz)) {
                return err.invalid_state;
            }
        }
    }

    // 4. Attach DMAC completion callback and initialize SSIE registers.
    if (self.hw.dmac_attach_callback) |attach_fn| {
        const cb_rc = attach_fn(
            self.hw.ctx,
            self.cfg.dmac_channel,
            Ra8SsieSink.dmacCallbackTrampoline,
            @ptrCast(self),
        );
        if (cb_rc != err.ok) return cb_rc;
    }

    const init_rc = self.hw.ssie_init(self.hw.ctx, self.cfg.ssie_channel, &ssie_cfg);
    if (init_rc != err.ok) return init_rc;
    _ = self.setMute(true);

    // 5. Commit new configuration and zero ping-pong buffers cleanly.
    if (rate_changed) self.stats.rate_switches += 1;
    if (self.configured and self.clock_family != new_family) {
        self.clock_family_switches += 1;
    }

    self.spec = spec.*;
    self.active_ssie_cfg = ssie_cfg;
    self.clock_family = new_family;
    self.configured = true;
    self.paused = false;
    self.drained = false;
    self.underrun_muted = false;
    self.dop_marker_phase = 0;
    self.resetBuffers();

    // 6. Post-rate-switch hook (e.g., external DAC format sync before unmute).
    if (self.clock_hooks.on_post_rate_switch) |post_fn| {
        if (!post_fn(self.clock_hooks.ctx, spec.sample_rate_hz, new_family)) {
            return err.invalid_state;
        }
    }

    return err.ok;
}

fn ssieWriteFrames(
    ctx: ?*anyopaque,
    data: ?*const anyopaque,
    frame_count: u32,
    out_written: ?*u32,
) u16 {
    const self = ssieCast(ctx) orelse return err.null_ptr;
    const written_ptr = out_written orelse return err.null_ptr;
    written_ptr.* = 0;
    if (!self.configured) return err.not_initialized;
    if (self.paused) return err.invalid_state;
    if (frame_count == 0) return err.ok;
    const src: [*]const u8 = @ptrCast(data orelse return err.null_ptr);

    self.stats.write_calls += 1;
    self.draining = false;
    self.drained = false;

    const fmt = SampleFormat.fromByte(self.spec.format) orelse return err.invalid_state;
    const wpf = self.wordsPerFrame();
    const bpf = self.spec.bytesPerFrame();
    if (wpf == 0 or bpf == 0) return err.not_supported;

    var submitted: u32 = 0;
    while (submitted < frame_count) {
        const wh = self.selectWritableHalf() orelse break;
        const buf = self.buffers[wh];
        const rem_words = buf.len - self.fill_words[wh];
        const avail_frames: u32 = @intCast(@min(@as(usize, frame_count - submitted), rem_words / wpf));
        if (avail_frames == 0) {
            if (self.fill_words[wh] > 0) {
                const commit_rc = self.commitHalf(wh);
                if (commit_rc != err.ok) return commit_rc;
                continue;
            }
            break;
        }

        self.half_state[wh] = .filling;
        var f: u32 = 0;
        while (f < avail_frames) : (f += 1) {
            const frame_off: usize = @as(usize, submitted + f) * @as(usize, bpf);
            switch (fmt) {
                .pcm_s16le => {
                    if (self.cfg.packing == .packed_s16) {
                        var ch: u8 = 0;
                        while (ch < self.spec.channels) : (ch += 2) {
                            const lo_off = frame_off + @as(usize, ch) * 2;
                            const lo: u16 = std.mem.readInt(u16, src[lo_off..][0..2], .little);
                            const hi: u16 = if (ch + 1 < self.spec.channels)
                                std.mem.readInt(u16, src[lo_off + 2 ..][0..2], .little)
                            else
                                0;
                            buf[self.fill_words[wh]] = @as(u32, lo) | (@as(u32, hi) << 16);
                            self.fill_words[wh] += 1;
                        }
                    } else {
                        var ch: u8 = 0;
                        while (ch < self.spec.channels) : (ch += 1) {
                            const ch_off = frame_off + @as(usize, ch) * 2;
                            const s16_bits: u16 = std.mem.readInt(u16, src[ch_off..][0..2], .little);
                            buf[self.fill_words[wh]] = @as(u32, s16_bits) << 16;
                            self.fill_words[wh] += 1;
                        }
                    }
                },
                .pcm_s24le => {
                    var ch: u8 = 0;
                    while (ch < self.spec.channels) : (ch += 1) {
                        const ch_off = frame_off + @as(usize, ch) * 3;
                        const raw24: u32 = @as(u32, src[ch_off]) |
                            (@as(u32, src[ch_off + 1]) << 8) |
                            (@as(u32, src[ch_off + 2]) << 16);
                        buf[self.fill_words[wh]] = packS24Word(raw24, self.cfg.alignment_24bit);
                        self.fill_words[wh] += 1;
                    }
                },
                .pcm_s32le => {
                    var ch: u8 = 0;
                    while (ch < self.spec.channels) : (ch += 1) {
                        const ch_off = frame_off + @as(usize, ch) * 4;
                        const raw32: u32 = std.mem.readInt(u32, src[ch_off..][0..4], .little);
                        const word: u32 = if (self.spec.bit_depth == 24)
                            packS24Word(raw32, self.cfg.alignment_24bit)
                        else
                            raw32;
                        buf[self.fill_words[wh]] = word;
                        self.fill_words[wh] += 1;
                    }
                },
                .pcm_f32le => return err.not_supported,
            }
        }

        submitted += avail_frames;
        self.stats.frames_written += avail_frames;
        self.stats.bytes_written += @as(u64, avail_frames) * @as(u64, bpf);

        // Commit this half once full (no room for another frame).
        if (self.fill_words[wh] + wpf > buf.len) {
            const commit_rc = self.commitHalf(wh);
            if (commit_rc != err.ok) return commit_rc;
        }
    }

    if (submitted == 0) {
        self.stats.overrun_count += 1;
        return err.buffer_full;
    }

    written_ptr.* = submitted;
    return err.ok;
}

fn ssieDrain(ctx: ?*anyopaque) u16 {
    const self = ssieCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;

    // Kick off any partial uncommitted buffer if DMA has not started yet.
    if (!self.dma_running) {
        if (self.half_state[self.write_half] == .filling and self.fill_words[self.write_half] > 0) {
            const rc = self.commitHalf(self.write_half);
            if (rc != err.ok) return rc;
        } else {
            _ = self.setMute(true);
            self.drained = true;
            return err.ok;
        }
    }

    self.draining = true;

    // If `dmac_is_active` is provided, bounded-poll until hardware goes idle.
    if (self.hw.dmac_is_active) |is_active_fn| {
        var polls: u32 = 0;
        while (self.dma_running and polls < self.cfg.drain_poll_limit) : (polls += 1) {
            var active: bool = false;
            const rc = is_active_fn(self.hw.ctx, self.cfg.dmac_channel, &active);
            if (rc != err.ok) return rc;
            if (!active) {
                self.onDmaComplete();
            }
        }
        if (self.dma_running) return err.hw_timeout;
    }

    return err.ok;
}

fn ssiePause(ctx: ?*anyopaque, paused: bool) u16 {
    const self = ssieCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;
    if (paused and !self.paused) {
        self.stats.pause_count += 1;
        _ = self.setMute(true);
    } else if (!paused and self.paused) {
        if (!self.underrun_muted) {
            _ = self.setMute(false);
        }
    }
    self.paused = paused;
    return err.ok;
}

fn ssieStop(ctx: ?*anyopaque) u16 {
    const self = ssieCast(ctx) orelse return err.null_ptr;
    if (self.configured or self.dma_running) {
        _ = self.setMute(true);
        _ = self.hw.dmac_stop(self.hw.ctx, self.cfg.dmac_channel);
        _ = self.hw.ssie_stop(self.hw.ctx, self.cfg.ssie_channel);
        if (self.hw.dmac_attach_callback) |attach_fn| {
            _ = attach_fn(self.hw.ctx, self.cfg.dmac_channel, null, null);
        }
        _ = self.hw.ssie_deinit(self.hw.ctx, self.cfg.ssie_channel);
    }
    self.dma_running = false;
    self.configured = false;
    self.paused = false;
    self.drained = true;
    self.underrun_muted = false;
    self.resetBuffers();
    return err.ok;
}

fn ssieGetCaps(ctx: ?*anyopaque, out_caps: ?*SinkCapabilities) u16 {
    const self = ssieCast(ctx) orelse return err.null_ptr;
    const caps = out_caps orelse return err.null_ptr;
    const half_words = @min(self.buffers[0].len, self.buffers[1].len);
    caps.* = .{
        .min_sample_rate_hz = sink_mod.min_sample_rate_hz,
        .max_sample_rate_hz = sink_mod.max_sample_rate_hz,
        .max_channels = sink_mod.max_supported_channels,
        .supported_format_mask = SampleFormat.pcm_s16le.bitMask() |
            SampleFormat.pcm_s24le.bitMask() |
            SampleFormat.pcm_s32le.bitMask(),
        .supports_drain = 1,
        .supports_pause = 1,
        .supports_rate_switch = 1,
        .fifo_frames = ssie_fifo_words,
        .dma_burst_frames = @intCast(@min(half_words / 2, std.math.maxInt(u32))),
    };
    return err.ok;
}

fn ssieGetStats(ctx: ?*anyopaque, out_stats: ?*SinkStats) u16 {
    const self = ssieCast(ctx) orelse return err.null_ptr;
    const out = out_stats orelse return err.null_ptr;
    out.* = self.stats;
    return err.ok;
}

const ra8_ssie_ops: ra8_audio_sink_ops = .{
    .configure = ssieConfigure,
    .write_frames = ssieWriteFrames,
    .drain = ssieDrain,
    .pause = ssiePause,
    .stop = ssieStop,
    .get_caps = ssieGetCaps,
    .get_stats = ssieGetStats,
};

// ---------------------------------------------------------------------------
// Deterministic Unit Tests
// ---------------------------------------------------------------------------

const MockHalState = struct {
    const Event = enum(u8) {
        ssie_init,
        ssie_deinit,
        ssie_start,
        ssie_stop,
        ssie_mute_on,
        ssie_mute_off,
        dmac_start,
        dmac_stop,
        pre_rate_switch,
        select_clock_family,
        post_rate_switch,
    };

    events: [64]Event = undefined,
    event_len: usize = 0,

    last_ssie_ch: u8 = 0xFF,
    last_ssie_cfg: SsieCfg = .{},
    last_ssie_dir: u8 = 0,
    ssie_running: bool = false,
    ssie_muted: bool = true,

    last_dmac_ch: u8 = 0xFF,
    last_dmac_cfg: DmacConfig = .{},
    last_dmac_trigger: u16 = 0,
    dmac_active: bool = false,
    dmac_cb: ?DmacCallbackFn = null,
    dmac_cb_ctx: ?*anyopaque = null,

    last_clock_family: ClockFamily = .family_48k,
    last_clock_rate: u32 = 0,
    fail_clock_select: bool = false,

    dma_transfers: [16]struct { src: u32, dst: u32, count: u16 } = undefined,
    dma_transfer_count: usize = 0,

    fn record(self: *MockHalState, ev: Event) void {
        if (self.event_len < self.events.len) {
            self.events[self.event_len] = ev;
            self.event_len += 1;
        }
    }

    fn hwOps(self: *MockHalState) HwOps {
        return .{
            .ctx = @ptrCast(self),
            .ssie_init = onSsieInit,
            .ssie_deinit = onSsieDeinit,
            .ssie_start = onSsieStart,
            .ssie_stop = onSsieStop,
            .ssie_mute = onSsieMute,
            .dmac_start = onDmacStart,
            .dmac_stop = onDmacStop,
            .dmac_attach_callback = onDmacAttach,
            .dmac_is_active = onDmacIsActive,
        };
    }

    fn clockHooks(self: *MockHalState) ClockSwitchHooks {
        return .{
            .ctx = @ptrCast(self),
            .on_pre_rate_switch = onPreRate,
            .on_select_clock_family = onSelectFamily,
            .on_post_rate_switch = onPostRate,
        };
    }

    fn cast(ctx: ?*anyopaque) *MockHalState {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn onSsieInit(ctx: ?*anyopaque, ch: u8, cfg: *const SsieCfg) u16 {
        const s = cast(ctx);
        s.last_ssie_ch = ch;
        s.last_ssie_cfg = cfg.*;
        s.record(.ssie_init);
        return err.ok;
    }

    fn onSsieDeinit(ctx: ?*anyopaque, _: u8) u16 {
        const s = cast(ctx);
        s.ssie_running = false;
        s.record(.ssie_deinit);
        return err.ok;
    }

    fn onSsieStart(ctx: ?*anyopaque, _: u8, dir: u8) u16 {
        const s = cast(ctx);
        s.last_ssie_dir = dir;
        s.ssie_running = true;
        s.record(.ssie_start);
        return err.ok;
    }

    fn onSsieStop(ctx: ?*anyopaque, _: u8) u16 {
        const s = cast(ctx);
        s.ssie_running = false;
        s.record(.ssie_stop);
        return err.ok;
    }

    fn onSsieMute(ctx: ?*anyopaque, _: u8, enable: bool) u16 {
        const s = cast(ctx);
        s.ssie_muted = enable;
        s.record(if (enable) .ssie_mute_on else .ssie_mute_off);
        return err.ok;
    }

    fn onDmacStart(ctx: ?*anyopaque, ch: u8, cfg: *const DmacConfig, trigger: u16) u16 {
        const s = cast(ctx);
        s.last_dmac_ch = ch;
        s.last_dmac_cfg = cfg.*;
        s.last_dmac_trigger = trigger;
        s.dmac_active = true;
        if (s.dma_transfer_count < s.dma_transfers.len) {
            s.dma_transfers[s.dma_transfer_count] = .{
                .src = cfg.src,
                .dst = cfg.dst,
                .count = cfg.count,
            };
            s.dma_transfer_count += 1;
        }
        s.record(.dmac_start);
        return err.ok;
    }

    fn onDmacStop(ctx: ?*anyopaque, _: u8) u16 {
        const s = cast(ctx);
        s.dmac_active = false;
        s.record(.dmac_stop);
        return err.ok;
    }

    fn onDmacAttach(ctx: ?*anyopaque, _: u8, cb: ?DmacCallbackFn, cb_ctx: ?*anyopaque) u16 {
        const s = cast(ctx);
        s.dmac_cb = cb;
        s.dmac_cb_ctx = cb_ctx;
        return err.ok;
    }

    fn onDmacIsActive(ctx: ?*anyopaque, _: u8, out_active: *bool) u16 {
        const s = cast(ctx);
        out_active.* = s.dmac_active;
        return err.ok;
    }

    fn onPreRate(ctx: ?*anyopaque, _: u32, _: ClockFamily) bool {
        const s = cast(ctx);
        // Hardware safety invariant: SSIE must be muted and DMA stopped before switching.
        if (!s.ssie_muted or s.dmac_active or s.ssie_running) return false;
        s.record(.pre_rate_switch);
        return true;
    }

    fn onSelectFamily(ctx: ?*anyopaque, fam: ClockFamily, rate_hz: u32) bool {
        const s = cast(ctx);
        if (!s.ssie_muted or s.dmac_active) return false;
        if (s.fail_clock_select) return false;
        s.last_clock_family = fam;
        s.last_clock_rate = rate_hz;
        s.record(.select_clock_family);
        return true;
    }

    fn onPostRate(ctx: ?*anyopaque, _: u32, _: ClockFamily) bool {
        const s = cast(ctx);
        s.record(.post_rate_switch);
        return true;
    }

    fn fireDmaComplete(self: *MockHalState) void {
        self.dmac_active = false;
        if (self.dmac_cb) |cb| {
            cb(self.dmac_cb_ctx, self.last_dmac_ch);
        }
    }
};

test "Ra8SsieSink ping-pong DMA handoff streams 24-bit packed PCM across ping and pong halves" {
    var mock = MockHalState{};
    var ping: [4]u32 = @splat(0);
    var pong: [4]u32 = @splat(0);

    var ssie_sink = Ra8SsieSink.init(
        mock.hwOps(),
        .{
            .ssie_channel = 0,
            .dmac_channel = 8, // CPU1 DMAC1 channel
            .dmac_trigger_event = 0x0B0,
            .alignment_24bit = .left_aligned,
        },
        &ping,
        &pong,
    );
    var sink = ssie_sink.asSink();

    const spec = StreamSpec{
        .sample_rate_hz = 96_000,
        .channels = 2,
        .bit_depth = 24,
        .format = @backingInt(SampleFormat.pcm_s24le),
    };
    try std.testing.expectEqual(err.ok, sink.configure(&spec));
    try std.testing.expectEqual(@as(u8, SsieDwl.bits_24), mock.last_ssie_cfg.data_word);
    try std.testing.expectEqual(@as(u8, SsieSwl.bits_32), mock.last_ssie_cfg.system_word);
    try std.testing.expectEqual(@as(u8, 3), mock.last_ssie_cfg.bclk_div); // 49.152 MHz / (96k*2*32) = 8 -> CKDV=3

    // 4 stereo frames of packed 24-bit PCM = 24 bytes -> fills ping (2 frames = 4 words) + pong (2 frames = 4 words).
    const pcm24 = [_]u8{
        0x56, 0x34, 0x12, 0x00, 0x00, 0x80, // frame 0: +0x123456, -0x800000
        0xFF, 0xFF, 0x7F, 0x01, 0x00, 0x00, // frame 1: +0x7FFFFF, +0x000001
        0xAA, 0xBB, 0xCC, 0x11, 0x22, 0x33, // frame 2 -> pong[0..1]
        0x44, 0x55, 0x66, 0x77, 0x88, 0x99, // frame 3 -> pong[2..3]
    };

    var written: u32 = 0;
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&pcm24), 4, &written));
    try std.testing.expectEqual(@as(u32, 4), written);
    try std.testing.expect(ssie_sink.dma_running);
    try std.testing.expect(!mock.ssie_muted);
    try std.testing.expectEqual(ssiftdrAddr(0), mock.last_dmac_cfg.dst);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&ping[0]))), mock.last_dmac_cfg.src);
    try std.testing.expectEqual(@as(u16, 4), mock.last_dmac_cfg.count);
    try std.testing.expectEqual(@as(u16, 0x0B0), mock.last_dmac_trigger);
    try std.testing.expectEqual(@as(u32, 0x1234_5600), ping[0]);
    try std.testing.expectEqual(@as(u32, 0x8000_0000), ping[1]);
    try std.testing.expectEqual(@as(u32, 0x7FFF_FF00), ping[2]);
    try std.testing.expectEqual(@as(u32, 0x0000_0100), ping[3]);
    try std.testing.expectEqual(@as(u32, 0xCCBB_AA00), pong[0]);
    try std.testing.expectEqual(@as(u32, 0x3322_1100), pong[1]);

    // Both ping (active) and pong (ready) are full; another write returns buffer_full cleanly.
    try std.testing.expectEqual(err.buffer_full, sink.writeFrames(@ptrCast(&pcm24), 1, &written));
    try std.testing.expectEqual(@as(u32, 1), ssie_sink.stats.overrun_count);

    // DMA finishes ping -> seamlessly hands off to pong!
    mock.fireDmaComplete();
    try std.testing.expectEqual(@as(u64, 1), ssie_sink.ping_pong_swaps);
    try std.testing.expectEqual(@as(u1, 1), ssie_sink.active_half);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&pong[0]))), mock.last_dmac_cfg.src);
    try std.testing.expectEqual(HalfState.empty, ssie_sink.half_state[0]);

    // Producer refills ping while pong is active.
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&pcm24), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expectEqual(HalfState.ready, ssie_sink.half_state[0]);

    // DMA finishes pong -> swaps back to ping!
    mock.fireDmaComplete();
    try std.testing.expectEqual(@as(u64, 2), ssie_sink.ping_pong_swaps);
    try std.testing.expectEqual(@as(u1, 0), ssie_sink.active_half);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&ping[0]))), mock.last_dmac_cfg.src);

    // Drain finishes cleanly once DMA completes.
    mock.dmac_active = false;
    try std.testing.expectEqual(err.ok, sink.drain());
    try std.testing.expect(ssie_sink.drained);
    try std.testing.expect(!ssie_sink.dma_running);
    try std.testing.expect(mock.ssie_muted);
}

test "Ra8SsieSink underrun zero-fills DMA buffer, mutes SSIE, and recovers cleanly" {
    var mock = MockHalState{};
    var ping: [4]u32 = @splat(0xDEAD_BEEF);
    var pong: [4]u32 = @splat(0xDEAD_BEEF);

    var ssie_sink = Ra8SsieSink.init(mock.hwOps(), .{ .ssie_channel = 1, .dmac_channel = 2 }, &ping, &pong);
    var sink = ssie_sink.asSink();

    const spec = StreamSpec{
        .sample_rate_hz = 48_000,
        .channels = 2,
        .bit_depth = 32,
        .format = @backingInt(SampleFormat.pcm_s32le),
    };
    try std.testing.expectEqual(err.ok, sink.configure(&spec));
    try std.testing.expectEqual(ssiftdrAddr(1), @as(u32, 0x4025_D118));

    // Fill only ping (2 stereo frames = 4 words), leave pong empty.
    var s32 = [_]i32{ 0x1111_1111, 0x2222_2222, 0x3333_3333, 0x4444_4444 };
    var written: u32 = 0;
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&s32), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expect(!mock.ssie_muted);

    // DMA finishes ping while pong is empty -> UNDERRUN!
    mock.fireDmaComplete();
    try std.testing.expectEqual(@as(u32, 1), ssie_sink.stats.underrun_count);
    try std.testing.expectEqual(@as(u32, 1), ssie_sink.underrun_zero_fills);
    try std.testing.expect(mock.ssie_muted);
    try std.testing.expect(ssie_sink.isUnderrunMuted());
    // Ping buffer must be deterministically zero-filled and re-armed to hold DAC PLL lock.
    for (ping) |w| try std.testing.expectEqual(@as(u32, 0), w);
    try std.testing.expect(mock.dmac_active);
    try std.testing.expectEqual(ssiftdrAddr(1), mock.last_dmac_cfg.dst);

    // Producer catches up and writes fresh audio into pong.
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&s32), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expectEqual(HalfState.ready, ssie_sink.half_state[1]);

    // Next DMA completion swaps to pong and automatically unmutes SSIE!
    mock.fireDmaComplete();
    try std.testing.expect(!mock.ssie_muted);
    try std.testing.expect(!ssie_sink.isUnderrunMuted());
    try std.testing.expectEqual(@as(u1, 1), ssie_sink.active_half);
    try std.testing.expectEqual(@as(u32, 0x1111_1111), pong[0]);
}

test "Ra8SsieSink DoP v1.1 framing alternates 0x05/0xFA markers and supports right-aligned 24-bit" {
    var mock = MockHalState{};
    var ping: [8]u32 = @splat(0);
    var pong: [8]u32 = @splat(0);

    var ssie_sink = Ra8SsieSink.init(
        mock.hwOps(),
        .{
            .ssie_channel = 0,
            .dmac_channel = 0,
            .alignment_24bit = .left_aligned,
            .stream_mode = .dop,
        },
        &ping,
        &pong,
    );
    var sink = ssie_sink.asSink();

    // DSD64 over DoP uses 176.4 kHz 24-bit stereo carrier (44.1 kHz clock family).
    const spec_dop = StreamSpec{
        .sample_rate_hz = 176_400,
        .channels = 2,
        .bit_depth = 24,
        .format = @backingInt(SampleFormat.pcm_s32le),
    };
    try std.testing.expectEqual(err.ok, sink.configure(&spec_dop));
    try std.testing.expectEqual(ClockFamily.family_44k1, ssie_sink.activeClockFamily());

    const left_dsd = [_]u8{ 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0 };
    const right_dsd = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x11, 0x22 };
    var dop_written: u32 = 0;
    try std.testing.expectEqual(err.ok, ssie_sink.writeDopFrames(&left_dsd, &right_dsd, &dop_written));
    try std.testing.expectEqual(@as(u32, 4), dop_written);
    try std.testing.expectEqual(@as(u64, 4), ssie_sink.dop_frames_written);

    // Frame 0: marker 0x05; Frame 1: marker 0xFA; Frame 2: 0x05; Frame 3: 0xFA.
    try std.testing.expectEqual(@as(u32, 0x0512_3400), ping[0]);
    try std.testing.expectEqual(@as(u32, 0x05AA_BB00), ping[1]);
    try std.testing.expectEqual(@as(u32, 0xFA56_7800), ping[2]);
    try std.testing.expectEqual(@as(u32, 0xFACC_DD00), ping[3]);
    try std.testing.expectEqual(@as(u32, 0x059A_BC00), ping[4]);
    try std.testing.expectEqual(@as(u32, 0x05EE_FF00), ping[5]);
    try std.testing.expectEqual(@as(u32, 0xFADE_F000), ping[6]);
    try std.testing.expectEqual(@as(u32, 0xFA11_2200), ping[7]);

    // Verify right-aligned 24-bit sign-extension helper too.
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), packS24Word(0x00FF_FFFF, .right_aligned));
    try std.testing.expectEqual(@as(u32, 0x0012_3456), packS24Word(0x0012_3456, .right_aligned));
    try std.testing.expectEqual(@as(u32, 0x0512_3400 >> 8), packDopWord(0x05, 0x12, 0x34, .right_aligned));
}

test "Ra8SsieSink clock-family switching sequences mute, stop, hooks, and re-init cleanly" {
    var mock = MockHalState{};
    var ping: [4]u32 = @splat(0);
    var pong: [4]u32 = @splat(0);

    var ssie_sink = Ra8SsieSink.init(mock.hwOps(), .{ .packing = .packed_s16 }, &ping, &pong);
    ssie_sink.setClockHooks(mock.clockHooks());
    var sink = ssie_sink.asSink();

    const spec44 = StreamSpec{
        .sample_rate_hz = 44_100,
        .channels = 2,
        .bit_depth = 16,
        .format = @backingInt(SampleFormat.pcm_s16le),
    };
    try std.testing.expectEqual(err.ok, sink.configure(&spec44));
    try std.testing.expectEqual(ClockFamily.family_44k1, mock.last_clock_family);
    try std.testing.expectEqual(@as(u32, 44_100), mock.last_clock_rate);

    // Start active streaming at 44.1 kHz.
    var s16 = [_]i16{ 100, -100, 200, -200, 300, -300, 400, -400 };
    var written: u32 = 0;
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&s16), 4, &written));
    try std.testing.expect(!mock.ssie_muted);
    try std.testing.expect(mock.dmac_active);

    // Switch to 96 kHz (48 kHz oscillator family) and 4-channel TDM.
    mock.event_len = 0;
    const spec96 = StreamSpec{
        .sample_rate_hz = 96_000,
        .channels = 4,
        .bit_depth = 24,
        .format = @backingInt(SampleFormat.pcm_s24le),
    };
    try std.testing.expectEqual(err.ok, sink.configure(&spec96));
    try std.testing.expectEqual(ClockFamily.family_48k, ssie_sink.activeClockFamily());
    try std.testing.expectEqual(@as(u32, 1), ssie_sink.stats.rate_switches);
    try std.testing.expectEqual(@as(u32, 1), ssie_sink.clock_family_switches);
    try std.testing.expectEqual(@as(u8, SsieFormat.tdm_4), mock.last_ssie_cfg.format);

    // Verify exact ordering: mute_on -> dmac_stop -> ssie_stop -> pre -> select_clock -> ssie_init -> mute_on -> post.
    const expected = [_]MockHalState.Event{
        .ssie_mute_on,
        .dmac_stop,
        .ssie_stop,
        .pre_rate_switch,
        .select_clock_family,
        .ssie_init,
        .ssie_mute_on,
        .post_rate_switch,
    };
    try std.testing.expectEqualSlices(MockHalState.Event, &expected, mock.events[0..mock.event_len]);

    // If clock-family selection fails, sink remains safely muted & stopped.
    mock.fail_clock_select = true;
    try std.testing.expectEqual(err.invalid_state, sink.configure(&spec44));
    try std.testing.expect(mock.ssie_muted);
    try std.testing.expect(!ssie_sink.dma_running);
}

test "HwOps.bindRa8Hal binds directly to ra8_hal ssie and dmac namespaces" {
    const FakeHal = struct {
        var inited_ch: u8 = 0xFF;
        var started_dmac_ch: u8 = 0xFF;
        var last_trigger: u16 = 0;
        var last_dst: u32 = 0;

        pub const ssie = struct {
            pub const Cfg = SsieCfg;
            pub const Status = SsieStatus;
            pub fn init(ch: u8, _: ?*const Cfg) u16 {
                inited_ch = ch;
                return err.ok;
            }
            pub fn deinit(_: u8) u16 {
                return err.ok;
            }
            pub fn start(_: u8, _: u8) u16 {
                return err.ok;
            }
            pub fn stop(_: u8) u16 {
                return err.ok;
            }
            pub fn mute(_: u8, _: bool) u16 {
                return err.ok;
            }
            pub fn getStatus(_: u8, out: ?*Status) u16 {
                out.?.* = .{};
                return err.ok;
            }
            pub fn clearStatus(_: u8, _: u32) u16 {
                return err.ok;
            }
        };

        pub const dmac = struct {
            pub const Config = DmacConfig;
            pub fn start(ch: u8, cfg: ?*const DmacConfig) u16 {
                started_dmac_ch = ch;
                last_dst = cfg.?.dst;
                return err.ok;
            }
            pub fn startTriggered(ch: u8, cfg: ?*const DmacConfig, trigger: u16) u16 {
                started_dmac_ch = ch;
                last_trigger = trigger;
                last_dst = cfg.?.dst;
                return err.ok;
            }
            pub fn stop(_: u8) u16 {
                return err.ok;
            }
            pub fn attachCallback(_: u8, _: ?DmacCallbackFn, _: ?*anyopaque) u16 {
                return err.ok;
            }
            pub fn isActive(_: u8, out: ?*bool) u16 {
                out.?.* = false;
                return err.ok;
            }
        };
    };

    const ops = HwOps.bindRa8Hal(FakeHal);
    var ping: [4]u32 = @splat(0);
    var pong: [4]u32 = @splat(0);
    var ssie_sink = Ra8SsieSink.init(ops, .{
        .ssie_channel = 0,
        .dmac_channel = 9,
        .dmac_trigger_event = 0x0B0,
    }, &ping, &pong);
    var sink = ssie_sink.asSink();

    const spec = StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 24, .format = @backingInt(SampleFormat.pcm_s24le) };
    try std.testing.expectEqual(err.ok, sink.configure(&spec));
    try std.testing.expectEqual(@as(u8, 0), FakeHal.inited_ch);

    const frames = [_][2]i32{ .{ 0x0010_0000, -0x0010_0000 }, .{ 0x0020_0000, -0x0020_0000 } };
    try std.testing.expectEqual(@as(usize, 2), ssie_sink.writeStereoI32(&frames, 24));
    try std.testing.expectEqual(@as(u8, 9), FakeHal.started_dmac_ch);
    try std.testing.expectEqual(@as(u16, 0x0B0), FakeHal.last_trigger);
    try std.testing.expectEqual(ssiftdrAddr(0), FakeHal.last_dst);
    try std.testing.expectEqual(err.ok, ssie_sink.pollHwStatus());
    try std.testing.expectEqual(err.ok, sink.stop());
}
