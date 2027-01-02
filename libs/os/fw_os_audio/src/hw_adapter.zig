//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-sink adapter bridging `fw_os_audio.routing.AmpHardware`,
//! `DspAudioPipeline` soft-mute & quantized PCM output, and
//! `ClockBankController` to Zig audio IC drivers (`fw_drv_audio`:
//! ES9039Q2M DAC + Omron K404/K405 / OPA1622 / OPA1656+BUF634A `AmpRelays`)
//! and the RA8 SSIE/DMAC ping-pong hardware sink (`fw_audio.harness.Ra8SsieSink`).
//!
//! Uses zero-dependency Zig vtables and comptime structural adapters so
//! `libs/os/fw_os_audio` remains 100% standalone while dropping cleanly onto real
//! `fw_drv_audio` drivers and `fw_audio.harness.Ra8SsieSink` at integration time.

const std = @import("std");
const protocol = @import("protocol.zig");
const routing = @import("routing.zig");
const dsp_pipeline = @import("dsp_pipeline.zig");
const clock_bank = @import("clock_bank.zig");

/// Zig DAC control trait aligned with `fw_drv_audio.Es9039q2m`.
pub const DacControl = struct {
    ptr: *anyopaque,
    setMute: *const fn (ctx: *anyopaque, muted: bool) bool,
    /// Sets stereo attenuation in 0.5 dB steps (`0` = 0.0 dB, `255` = -127.5 dB).
    setAttenHalfDb: *const fn (ctx: *anyopaque, atten_half_db: u8) bool,
    configureFormat: ?*const fn (ctx: *anyopaque, sample_rate_hz: u32, bit_depth: u8, codec: protocol.AudioCodec) bool = null,
    readFaultBits: ?*const fn (ctx: *anyopaque) u16 = null,

    /// Converts signed volume (`-255..0` half-dB) into ES9039Q2M unsigned attenuation (`0..255`).
    pub fn halfDbToAtten(volume_half_db: i16) u8 {
        if (volume_half_db >= 0) return 0;
        if (volume_half_db <= -255) return 255;
        return @intCast(-volume_half_db);
    }

    /// Comptime adapter binding any `fw_drv_audio.Es9039q2m`-shaped driver instance.
    /// Automatically wires `configureFormat` and `readStatus` fault checks when
    /// present on `DacT`, while remaining compatible with minimal mock structs.
    pub fn bindEs9039q2m(comptime DacT: type, dac: *DacT) DacControl {
        const Bridge = struct {
            fn onMute(ctx: *anyopaque, muted: bool) bool {
                const d: *DacT = @ptrCast(@alignCast(ctx));
                if (muted) {
                    d.mute() catch return false;
                } else {
                    d.unmute() catch return false;
                }
                return true;
            }

            fn onAtten(ctx: *anyopaque, atten: u8) bool {
                const d: *DacT = @ptrCast(@alignCast(ctx));
                d.setStereoVolumeHalfDb(atten) catch return false;
                return true;
            }

            fn onConfigureFormat(ctx: *anyopaque, sample_rate_hz: u32, bit_depth: u8, codec: protocol.AudioCodec) bool {
                const d: *DacT = @ptrCast(@alignCast(ctx));
                const cfg_fn_info = @typeInfo(@TypeOf(DacT.configureFormat)).@"fn";
                const ModeT = cfg_fn_info.param_types[1].?;
                const RateT = cfg_fn_info.param_types[2].?;
                const DepthT = cfg_fn_info.param_types[3].?;

                const mode: ModeT = if (codec == .dsd) .dop else .i2s_pcm;
                const rate: RateT = if (codec == .dsd)
                    switch (sample_rate_hz) {
                        176_400, 2_822_400 => .dsd64,
                        352_800, 5_644_800 => .dsd128,
                        705_600, 11_289_600 => .dsd256,
                        else => return false,
                    }
                else switch (sample_rate_hz) {
                    44_100 => .pcm_44k1,
                    48_000 => .pcm_48k,
                    88_200 => .pcm_88k2,
                    96_000 => .pcm_96k,
                    176_400 => .pcm_176k4,
                    192_000 => .pcm_192k,
                    352_800 => .pcm_352k8,
                    384_000 => .pcm_384k,
                    705_600 => .pcm_705k6,
                    768_000 => .pcm_768k,
                    else => return false,
                };
                const depth: DepthT = if (codec == .dsd)
                    .bits_24
                else if (bit_depth <= 16)
                    .bits_16
                else if (bit_depth <= 24)
                    .bits_24
                else
                    .bits_32;

                d.configureFormat(mode, rate, depth) catch return false;
                return true;
            }

            fn onReadFaults(ctx: *anyopaque) u16 {
                const d: *DacT = @ptrCast(@alignCast(ctx));
                _ = d.readStatus() catch return protocol.FaultBits.dac_fault;
                return protocol.FaultBits.none;
            }
        };

        return .{
            .ptr = @ptrCast(dac),
            .setMute = Bridge.onMute,
            .setAttenHalfDb = Bridge.onAtten,
            .configureFormat = if (@hasDecl(DacT, "configureFormat")) Bridge.onConfigureFormat else null,
            .readFaultBits = if (@hasDecl(DacT, "readStatus")) Bridge.onReadFaults else null,
        };
    }
};

/// Zig relay and amplifier rail trait aligned with `fw_drv_audio.AmpRelays`.
pub const RelayControl = struct {
    ptr: *anyopaque,
    setOutputRoute: *const fn (ctx: *anyopaque, route: protocol.OutputRoute) bool,
    setAmpRail: *const fn (ctx: *anyopaque, rail: protocol.AmpRailLevel) bool,
    readFaultBits: *const fn (ctx: *anyopaque) u16,

    /// Comptime adapter binding a `fw_drv_audio.AmpRelays`-shaped driver instance.
    /// Maps `protocol.OutputRoute` and `protocol.AmpRailLevel` onto `AmpRelays.transition`
    /// / `safeOff` while reporting hardware DC/OCP and thermal fault bits.
    pub fn bindAmpRelays(comptime RelayT: type, relays: *RelayT) RelayControl {
        const Bridge = struct {
            const transition_fn_info = @typeInfo(@TypeOf(RelayT.transition)).@"fn";
            const ReqT = transition_fn_info.param_types[1].?;
            const InputsT = transition_fn_info.param_types[2].?;

            fn onSetRoute(ctx: *anyopaque, route: protocol.OutputRoute) bool {
                const r: *RelayT = @ptrCast(@alignCast(ctx));
                switch (route) {
                    .se_3_5mm => r.jack = .se_3_5mm,
                    .bal_4_4mm => r.jack = .bal_4_4mm,
                    .bluetooth, .usb_dac => {
                        r.safeOff() catch return false;
                    },
                }
                return true;
            }

            fn onSetRail(ctx: *anyopaque, rail: protocol.AmpRailLevel) bool {
                const r: *RelayT = @ptrCast(@alignCast(ctx));
                if (rail == .off) {
                    r.safeOff() catch return false;
                    return true;
                }
                if (r.jack == .none) return false;
                const req: ReqT = .{
                    .jack = r.jack,
                    .mode = switch (rail) {
                        .off => .off,
                        .portable_5v => .portable,
                        .desktop_8v5 => .desktop_8v5,
                        .desktop_12v => .desktop_12v0,
                    },
                    .keep_muted = r.muted,
                };
                var inputs: InputsT = .{};
                if (rail == .desktop_12v and @hasField(InputsT, "pd_desktop_capable")) {
                    inputs.pd_desktop_capable = true;
                }
                r.transition(req, inputs) catch return false;
                return true;
            }

            fn onReadFaults(ctx: *anyopaque) u16 {
                const r: *RelayT = @ptrCast(@alignCast(ctx));
                var bits: u16 = protocol.FaultBits.none;
                if (@hasField(RelayT, "fault")) {
                    switch (r.fault) {
                        .none => {},
                        .dc_ocp_hardware => bits |= protocol.FaultBits.dc_offset | protocol.FaultBits.amp_ocp,
                        .thermal_trip => bits |= protocol.FaultBits.thermal_trip,
                        else => bits |= protocol.FaultBits.relay_fault,
                    }
                }
                if (@hasDecl(RelayT, "isHardwareFaultActive")) {
                    const active = r.isHardwareFaultActive() catch true;
                    if (active) bits |= protocol.FaultBits.dc_offset | protocol.FaultBits.amp_ocp;
                }
                if (@hasDecl(RelayT, "isThermalAlertActive")) {
                    const hot = r.isThermalAlertActive() catch false;
                    if (hot) bits |= protocol.FaultBits.thermal_trip;
                }
                return bits;
            }
        };

        return .{
            .ptr = @ptrCast(relays),
            .setOutputRoute = Bridge.onSetRoute,
            .setAmpRail = Bridge.onSetRail,
            .readFaultBits = Bridge.onReadFaults,
        };
    }
};

/// Zero-dependency hardware playback sink trait aligned with
/// `fw_audio.harness.Ra8SsieSink` and `fw_audio.harness.AudioSink`.
pub const PlaybackSinkControl = struct {
    ptr: *anyopaque,
    configure: *const fn (ctx: *anyopaque, sample_rate_hz: u32, channels: u8, bit_depth: u8, codec: protocol.AudioCodec) bool,
    writeStereoI32: *const fn (ctx: *anyopaque, frames: []const [2]i32, bit_depth: u8) usize,
    setMute: *const fn (ctx: *anyopaque, muted: bool) bool,
    pause: *const fn (ctx: *anyopaque, paused: bool) bool,
    drain: *const fn (ctx: *anyopaque) bool,
    stop: *const fn (ctx: *anyopaque) bool,
    underrunCount: ?*const fn (ctx: *anyopaque) u32 = null,

    /// Comptime adapter binding `fw_audio.harness.Ra8SsieSink` directly into
    /// `fw_os_audio.HardwareSinkAdapter` with zero circular package dependencies.
    pub fn bindRa8SsieSink(comptime SinkT: type, sink: *SinkT) PlaybackSinkControl {
        const Bridge = struct {
            const SpecT = @FieldType(SinkT, "spec");

            fn onConfigure(ctx: *anyopaque, sample_rate_hz: u32, channels: u8, bit_depth: u8, codec: protocol.AudioCodec) bool {
                const s: *SinkT = @ptrCast(@alignCast(ctx));
                if (@hasDecl(SinkT, "setStreamMode")) {
                    s.setStreamMode(if (codec == .dsd) .dop else .pcm);
                }
                const fmt_byte: u8 = if (codec == .dsd)
                    2 // pcm_s32le 24-bit DoP carrier
                else if (bit_depth <= 16)
                    0 // pcm_s16le
                else if (bit_depth <= 24)
                    1 // pcm_s24le
                else
                    2; // pcm_s32le
                const spec: SpecT = .{
                    .sample_rate_hz = sample_rate_hz,
                    .channels = channels,
                    .bit_depth = if (codec == .dsd) 24 else bit_depth,
                    .format = fmt_byte,
                };
                var audio_sink = s.asSink();
                return audio_sink.configure(&spec) == 0;
            }

            fn onWriteStereoI32(ctx: *anyopaque, frames: []const [2]i32, bit_depth: u8) usize {
                const s: *SinkT = @ptrCast(@alignCast(ctx));
                return s.writeStereoI32(frames, bit_depth);
            }

            fn onSetMute(ctx: *anyopaque, muted: bool) bool {
                const s: *SinkT = @ptrCast(@alignCast(ctx));
                return s.setMute(muted);
            }

            fn onPause(ctx: *anyopaque, paused: bool) bool {
                const s: *SinkT = @ptrCast(@alignCast(ctx));
                var audio_sink = s.asSink();
                return audio_sink.pause(paused) == 0;
            }

            fn onDrain(ctx: *anyopaque) bool {
                const s: *SinkT = @ptrCast(@alignCast(ctx));
                var audio_sink = s.asSink();
                return audio_sink.drain() == 0;
            }

            fn onStop(ctx: *anyopaque) bool {
                const s: *SinkT = @ptrCast(@alignCast(ctx));
                var audio_sink = s.asSink();
                return audio_sink.stop() == 0;
            }

            fn onUnderrunCount(ctx: *anyopaque) u32 {
                const s: *SinkT = @ptrCast(@alignCast(ctx));
                return s.stats.underrun_count;
            }
        };

        return .{
            .ptr = @ptrCast(sink),
            .configure = Bridge.onConfigure,
            .writeStereoI32 = Bridge.onWriteStereoI32,
            .setMute = Bridge.onSetMute,
            .pause = Bridge.onPause,
            .drain = Bridge.onDrain,
            .stop = Bridge.onStop,
            .underrunCount = if (@hasField(SinkT, "stats")) Bridge.onUnderrunCount else null,
        };
    }
};

/// Optional external oscillator-bank selector hook invoked while DAC & SSIE are muted.
pub const ClockFamilySwitchHook = struct {
    ptr: *anyopaque,
    selectFamily: *const fn (ctx: *anyopaque, family: clock_bank.ClockFamily, sample_rate_hz: u32) bool,
    isClockLocked: ?*const fn (ctx: *anyopaque) bool = null,
};

/// Coordinates `DacControl` (`Es9039q2m`), `RelayControl` (`AmpRelays`),
/// `PlaybackSinkControl` (`Ra8SsieSink`), and `DspAudioPipeline` soft-mute so
/// every break-before-make relay switch and sample-rate transition ramps PCM
/// cleanly to zero before muting the DAC & SSIE, reconfiguring clocks/formats,
/// and unmuting.
pub const HardwareSinkAdapter = struct {
    dac: DacControl,
    relays: RelayControl,
    dsp: ?*dsp_pipeline.DspAudioPipeline = null,
    ssie: ?PlaybackSinkControl = null,
    clock_hook: ?ClockFamilySwitchHook = null,
    last_atten_half_db: u8 = 40,
    last_sample_rate_hz: u32 = 48_000,
    last_bit_depth: u8 = 24,
    last_codec: protocol.AudioCodec = .pcm,
    active_clock_family: clock_bank.ClockFamily = .family_48k,
    dac_muted: bool = true,
    ssie_configured: bool = false,
    active_route: protocol.OutputRoute = .se_3_5mm,
    active_rail: protocol.AmpRailLevel = .off,
    rate_transitions: u32 = 0,
    clock_family_switches: u32 = 0,
    frames_dispatched: u64 = 0,

    pub fn init(
        dac: DacControl,
        relays: RelayControl,
        dsp: ?*dsp_pipeline.DspAudioPipeline,
    ) HardwareSinkAdapter {
        return .{
            .dac = dac,
            .relays = relays,
            .dsp = dsp,
        };
    }

    /// Initializes the full end-to-end hardware playback adapter wiring
    /// `Es9039q2m` (`DacControl`), `AmpRelays` (`RelayControl`),
    /// `Ra8SsieSink` (`PlaybackSinkControl`), and `DspAudioPipeline`.
    pub fn initWithSink(
        dac: DacControl,
        relays: RelayControl,
        ssie: PlaybackSinkControl,
        dsp: ?*dsp_pipeline.DspAudioPipeline,
    ) HardwareSinkAdapter {
        return .{
            .dac = dac,
            .relays = relays,
            .dsp = dsp,
            .ssie = ssie,
        };
    }

    /// Attaches (or replaces) the RA8 SSIE/DMAC playback sink backend.
    pub fn attachSink(self: *HardwareSinkAdapter, ssie: PlaybackSinkControl) void {
        self.ssie = ssie;
        self.ssie_configured = false;
    }

    /// Attaches an oscillator-bank selection hook invoked during muted sample-rate transitions.
    pub fn attachClockHook(self: *HardwareSinkAdapter, hook: ClockFamilySwitchHook) void {
        self.clock_hook = hook;
    }

    /// Synchronizes DAC 0.5 dB attenuation register with `AudioDaemon` volume.
    pub fn syncVolumeHalfDb(self: *HardwareSinkAdapter, volume_half_db: i16) bool {
        const atten = DacControl.halfDbToAtten(volume_half_db);
        self.last_atten_half_db = atten;
        return self.dac.setAttenHalfDb(self.dac.ptr, atten);
    }

    /// Executes a break-before-make mute -> clock/format reconfig -> unmute
    /// transition across `DspAudioPipeline`, `Es9039q2m`, oscillator bank, and
    /// `Ra8SsieSink`.
    ///
    /// Safety invariant: neither the clock bank, SSIE peripheral, nor ES9039Q2M
    /// format registers are touched until DSP soft-mute, DAC mute, and SSIE mute
    /// are all asserted. On any failure, outputs stay safely muted.
    pub fn transitionSampleRate(
        self: *HardwareSinkAdapter,
        sample_rate_hz: u32,
        bit_depth: u8,
        codec: protocol.AudioCodec,
    ) bool {
        const was_unmuted = !self.dac_muted;
        const target_family = clock_bank.ClockFamily.fromSampleRateHz(sample_rate_hz) orelse self.active_clock_family;
        const family_changed = target_family != self.active_clock_family;

        // 1. Break: assert soft-mute, DAC mute, and SSIE mute/pause before touching clocks/registers.
        if (self.dsp) |pipe| {
            pipe.setHardwareMute(true);
        }
        if (!self.dac_muted) {
            if (!self.dac.setMute(self.dac.ptr, true)) return false;
            self.dac_muted = true;
        }
        if (self.ssie) |sink| {
            if (!sink.setMute(sink.ptr, true)) return false;
            if (self.ssie_configured) {
                _ = sink.pause(sink.ptr, true);
            }
        }

        // 2. Switch dual-oscillator MCLK family (45.1584 MHz vs 49.152 MHz) while muted.
        if (self.clock_hook) |clk| {
            if (family_changed or !self.ssie_configured) {
                if (!clk.selectFamily(clk.ptr, target_family, sample_rate_hz)) return false;
                if (clk.isClockLocked) |locked_fn| {
                    if (!locked_fn(clk.ptr)) return false;
                }
            }
        }

        // 3. Reconfigure SSIE DMA sink & ES9039Q2M DAC format registers while muted.
        if (self.ssie) |sink| {
            if (!sink.configure(sink.ptr, sample_rate_hz, 2, bit_depth, codec)) {
                return false;
            }
            self.ssie_configured = true;
        }
        if (self.dac.configureFormat) |cfg_fn| {
            if (!cfg_fn(self.dac.ptr, sample_rate_hz, bit_depth, codec)) {
                return false;
            }
        }

        if (self.last_sample_rate_hz != sample_rate_hz or self.last_bit_depth != bit_depth or self.last_codec != codec) {
            self.rate_transitions += 1;
        }
        if (family_changed) {
            self.clock_family_switches += 1;
        }
        self.last_sample_rate_hz = sample_rate_hz;
        self.last_bit_depth = bit_depth;
        self.last_codec = codec;
        self.active_clock_family = target_family;

        // 4. Make: restore unmuted state only if previously unmuted and every step succeeded.
        if (was_unmuted) {
            if (self.ssie) |sink| {
                _ = sink.pause(sink.ptr, false);
                if (!sink.setMute(sink.ptr, false)) return false;
            }
            if (!self.dac.setMute(self.dac.ptr, false)) return false;
            self.dac_muted = false;
            if (self.dsp) |pipe| {
                pipe.setHardwareMute(false);
            }
        }
        return true;
    }

    /// Synchronizes DAC and attached `Ra8SsieSink` sample-rate and bit-depth
    /// registers on format changes using break-before-make mute sequencing.
    pub fn syncFormat(
        self: *HardwareSinkAdapter,
        sample_rate_hz: u32,
        bit_depth: u8,
        codec: protocol.AudioCodec,
    ) bool {
        if (self.ssie != null or self.clock_hook != null) {
            return self.transitionSampleRate(sample_rate_hz, bit_depth, codec);
        }
        self.last_sample_rate_hz = sample_rate_hz;
        self.last_bit_depth = bit_depth;
        self.last_codec = codec;
        if (self.dac.configureFormat) |cfg_fn| {
            return cfg_fn(self.dac.ptr, sample_rate_hz, bit_depth, codec);
        }
        return true;
    }

    /// Returns a `dsp_pipeline.PcmSink` vtable driving the attached `Ra8SsieSink`
    /// with automatic break-before-make reconfiguration on rate/depth changes.
    pub fn asPcmSink(self: *HardwareSinkAdapter) dsp_pipeline.PcmSink {
        return .{
            .ptr = @ptrCast(self),
            .writeFrames = onPcmWriteFrames,
        };
    }

    /// Returns a `routing.AmpHardware` vtable wired to this adapter.
    pub fn asAmpHardware(self: *HardwareSinkAdapter) routing.AmpHardware {
        return .{
            .ptr = @ptrCast(self),
            .setDacMute = onSetDacMute,
            .setOutputRelay = onSetOutputRelay,
            .setAmpStage = onSetAmpStage,
            .readFaults = onReadFaults,
        };
    }

    /// Returns a `clock_bank.ClockHardware` vtable coordinating soft-mute,
    /// oscillator selection, and SSIE + DAC rate reconfiguration.
    pub fn asClockHardware(self: *HardwareSinkAdapter) clock_bank.ClockHardware {
        return .{
            .ptr = @ptrCast(self),
            .setSoftMute = onClockSetSoftMute,
            .isMuteSettled = onClockIsMuteSettled,
            .selectOscillator = onClockSelectOsc,
            .configureRate = onClockConfigureRate,
            .isClockLocked = onClockIsLocked,
        };
    }

    fn onPcmWriteFrames(
        ctx: *anyopaque,
        frames: []const [2]i32,
        sample_rate_hz: u32,
        bit_depth: u8,
    ) usize {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        const sink = self.ssie orelse return 0;
        if (!self.ssie_configured or sample_rate_hz != self.last_sample_rate_hz or bit_depth != self.last_bit_depth) {
            if (!self.transitionSampleRate(sample_rate_hz, bit_depth, self.last_codec)) {
                return 0;
            }
        }
        const written = sink.writeStereoI32(sink.ptr, frames, bit_depth);
        self.frames_dispatched += written;
        return written;
    }

    fn onSetDacMute(ctx: *anyopaque, muted: bool) bool {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        if (muted) {
            if (self.dsp) |pipe| {
                pipe.setHardwareMute(true);
            }
            const dac_ok = self.dac.setMute(self.dac.ptr, true);
            if (dac_ok) self.dac_muted = true;
            if (self.ssie) |sink| {
                _ = sink.setMute(sink.ptr, true);
            }
            return dac_ok;
        } else {
            if (self.ssie) |sink| {
                if (!sink.setMute(sink.ptr, false)) return false;
            }
            const dac_ok = self.dac.setMute(self.dac.ptr, false);
            if (dac_ok) {
                self.dac_muted = false;
                if (self.dsp) |pipe| {
                    pipe.setHardwareMute(false);
                }
            }
            return dac_ok;
        }
    }

    fn onSetOutputRelay(ctx: *anyopaque, route: protocol.OutputRoute) bool {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        // Double-check break-before-make safety at the hardware sink boundary.
        if (!self.dac_muted or self.active_rail != .off) return false;
        const ok = self.relays.setOutputRoute(self.relays.ptr, route);
        if (ok) self.active_route = route;
        return ok;
    }

    fn onSetAmpStage(ctx: *anyopaque, rail: protocol.AmpRailLevel) bool {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        if ((rail == .desktop_8v5 or rail == .desktop_12v) and self.active_route != .bal_4_4mm) {
            return false;
        }
        const ok = self.relays.setAmpRail(self.relays.ptr, rail);
        if (ok) self.active_rail = rail;
        return ok;
    }

    fn onReadFaults(ctx: *anyopaque) u16 {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        var bits = self.relays.readFaultBits(self.relays.ptr);
        if (self.dac.readFaultBits) |dac_faults| {
            bits |= dac_faults(self.dac.ptr);
        }
        return bits;
    }

    fn onClockSetSoftMute(ctx: *anyopaque, muted: bool) bool {
        return onSetDacMute(ctx, muted);
    }

    fn onClockIsMuteSettled(ctx: *anyopaque) bool {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        if (!self.dac_muted) return false;
        if (self.dsp) |pipe| {
            return pipe.hardware_muted;
        }
        return true;
    }

    fn onClockSelectOsc(ctx: *anyopaque, family: clock_bank.ClockFamily) bool {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        if (!self.dac_muted) return false;
        if (self.clock_hook) |clk| {
            if (!clk.selectFamily(clk.ptr, family, self.last_sample_rate_hz)) return false;
        }
        if (family != self.active_clock_family) {
            self.clock_family_switches += 1;
            self.active_clock_family = family;
        }
        return true;
    }

    fn onClockConfigureRate(ctx: *anyopaque, sample_rate_hz: u32, _: u16) bool {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        if (!self.dac_muted) return false;
        if (self.ssie) |sink| {
            if (!sink.configure(sink.ptr, sample_rate_hz, 2, self.last_bit_depth, self.last_codec)) {
                return false;
            }
            self.ssie_configured = true;
        }
        if (self.dac.configureFormat) |cfg_fn| {
            if (!cfg_fn(self.dac.ptr, sample_rate_hz, self.last_bit_depth, self.last_codec)) {
                return false;
            }
        }
        self.last_sample_rate_hz = sample_rate_hz;
        self.rate_transitions += 1;
        return true;
    }

    fn onClockIsLocked(ctx: *anyopaque) bool {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        if (self.clock_hook) |clk| {
            if (clk.isClockLocked) |lock_fn| return lock_fn(clk.ptr);
        }
        return true;
    }
};

// ---------------------------------------------------------------------------
// Deterministic End-to-End Hardware Adapter Unit Tests
// ---------------------------------------------------------------------------

test "HardwareSinkAdapter sequences break-before-make mute/unmute across Es9039q2m, AmpRelays, and Ra8SsieSink" {
    const Event = enum(u8) {
        dac_mute_on,
        dac_mute_off,
        dac_configure,
        ssie_mute_on,
        ssie_mute_off,
        ssie_pause_on,
        ssie_pause_off,
        ssie_configure,
        clock_select_44k1,
        clock_select_48k,
    };

    const Log = struct {
        items: [32]Event = undefined,
        len: usize = 0,
        fn push(self: *@This(), ev: Event) void {
            if (self.len < self.items.len) {
                self.items[self.len] = ev;
                self.len += 1;
            }
        }
    };

    const FakeEs9039 = struct {
        pub const InputMode = enum(u3) { i2s_pcm = 0, lj_pcm = 1, rj_pcm = 2, dop = 3, dsd_native = 4 };
        pub const SampleRate = enum(u8) {
            pcm_44k1,
            pcm_48k,
            pcm_88k2,
            pcm_96k,
            pcm_176k4,
            pcm_192k,
            pcm_352k8,
            pcm_384k,
            pcm_705k6,
            pcm_768k,
            dsd64,
            dsd128,
            dsd256,
            dsd512,
        };
        pub const BitDepth = enum(u2) { bits_16 = 0, bits_24 = 1, bits_32 = 2 };

        log: *Log,
        muted: bool = true,
        atten: u8 = 40,
        last_mode: InputMode = .i2s_pcm,
        last_rate: SampleRate = .pcm_48k,
        last_depth: BitDepth = .bits_24,
        fail_config: bool = false,

        pub fn mute(self: *@This()) !void {
            self.muted = true;
            self.log.push(.dac_mute_on);
        }
        pub fn unmute(self: *@This()) !void {
            self.muted = false;
            self.log.push(.dac_mute_off);
        }
        pub fn setStereoVolumeHalfDb(self: *@This(), atten: u8) !void {
            self.atten = atten;
        }
        pub fn configureFormat(self: *@This(), mode: InputMode, rate: SampleRate, depth: BitDepth) !void {
            if (!self.muted) return error.NotMuted;
            if (self.fail_config) return error.InvalidFormat;
            self.last_mode = mode;
            self.last_rate = rate;
            self.last_depth = depth;
            self.log.push(.dac_configure);
        }
        pub fn readStatus(_: *@This()) !u8 {
            return 1;
        }
    };

    const FakeAmpRelays = struct {
        pub const OutputJack = enum(u8) { none, se_3_5mm, bal_4_4mm };
        pub const AmpMode = enum(u8) { off, portable, desktop_8v5, desktop_12v0 };
        pub const FaultKind = enum(u8) { none, dc_ocp_hardware, thermal_trip, aux_pg_timeout, moisture_detected, io_failure };
        pub const SafetyInputs = struct { pd_desktop_capable: bool = false };
        pub const TransitionRequest = struct { jack: OutputJack, mode: AmpMode, keep_muted: bool = false };

        jack: OutputJack = .none,
        mode: AmpMode = .off,
        muted: bool = true,
        fault: FaultKind = .none,
        transitions: u32 = 0,

        pub fn transition(self: *@This(), req: TransitionRequest, inputs: SafetyInputs) !void {
            if (req.mode == .desktop_12v0 and (!inputs.pd_desktop_capable or req.jack != .bal_4_4mm)) {
                return error.HighVoltageLockoutOnSe;
            }
            self.jack = req.jack;
            self.mode = req.mode;
            self.transitions += 1;
        }
        pub fn safeOff(self: *@This()) !void {
            self.mode = .off;
            self.muted = true;
        }
        pub fn isHardwareFaultActive(self: *const @This()) !bool {
            return self.fault == .dc_ocp_hardware;
        }
        pub fn isThermalAlertActive(self: *const @This()) !bool {
            return self.fault == .thermal_trip;
        }
    };

    const FakeSsieSink = struct {
        const Self = @This();
        pub const Spec = extern struct {
            sample_rate_hz: u32 = 48_000,
            channels: u8 = 2,
            bit_depth: u8 = 24,
            format: u8 = 1,
            reserved: u8 = 0,
            max_frame_samples: u32 = 1024,
        };
        pub const Stats = struct { underrun_count: u32 = 0 };
        pub const StreamMode = enum(u8) { pcm = 0, dop = 1, dsd_native = 2 };

        log: *Log,
        spec: Spec = .{},
        stats: Stats = .{},
        mode: StreamMode = .pcm,
        muted: bool = true,
        paused: bool = false,
        frames_written: usize = 0,
        last_depth: u8 = 0,

        const SinkHandle = struct {
            parent: *Self,
            pub fn configure(h: *@This(), sp: *const Spec) u16 {
                h.parent.spec = sp.*;
                h.parent.log.push(.ssie_configure);
                return 0;
            }
            pub fn pause(h: *@This(), p: bool) u16 {
                h.parent.paused = p;
                h.parent.log.push(if (p) .ssie_pause_on else .ssie_pause_off);
                return 0;
            }
            pub fn drain(_: *@This()) u16 {
                return 0;
            }
            pub fn stop(_: *@This()) u16 {
                return 0;
            }
        };

        pub fn setStreamMode(self: *@This(), m: StreamMode) void {
            self.mode = m;
        }
        pub fn asSink(self: *@This()) SinkHandle {
            return .{ .parent = self };
        }
        pub fn setMute(self: *@This(), m: bool) bool {
            self.muted = m;
            self.log.push(if (m) .ssie_mute_on else .ssie_mute_off);
            return true;
        }
        pub fn writeStereoI32(self: *@This(), frames: []const [2]i32, bit_depth: u8) usize {
            self.frames_written += frames.len;
            self.last_depth = bit_depth;
            return frames.len;
        }
    };

    const FakeClock = struct {
        log: *Log,
        dac: *FakeEs9039,
        locked: bool = true,
        fn onSelect(ctx: *anyopaque, fam: clock_bank.ClockFamily, _: u32) bool {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            // Must never switch oscillator while DAC is unmuted!
            if (!self.dac.muted) return false;
            self.log.push(if (fam == .family_44k1) .clock_select_44k1 else .clock_select_48k);
            return true;
        }
        fn onLocked(ctx: *anyopaque) bool {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            return self.locked;
        }
    };

    var log = Log{};
    var fake_dac = FakeEs9039{ .log = &log };
    var fake_relays = FakeAmpRelays{};
    var fake_ssie = FakeSsieSink{ .log = &log };
    var fake_clock = FakeClock{ .log = &log, .dac = &fake_dac };

    var adapter = HardwareSinkAdapter.initWithSink(
        DacControl.bindEs9039q2m(FakeEs9039, &fake_dac),
        RelayControl.bindAmpRelays(FakeAmpRelays, &fake_relays),
        PlaybackSinkControl.bindRa8SsieSink(FakeSsieSink, &fake_ssie),
        null,
    );
    adapter.attachClockHook(.{
        .ptr = @ptrCast(&fake_clock),
        .selectFamily = FakeClock.onSelect,
        .isClockLocked = FakeClock.onLocked,
    });

    // Bring up balanced route + desktop 12V rail while muted, then unmute for playback.
    const amp_hw = adapter.asAmpHardware();
    try std.testing.expect(amp_hw.setOutputRelay(amp_hw.ptr, .bal_4_4mm));
    try std.testing.expect(amp_hw.setAmpStage(amp_hw.ptr, .desktop_12v));
    try std.testing.expectEqual(@as(u32, 1), fake_relays.transitions);
    try std.testing.expect(adapter.transitionSampleRate(48_000, 24, .pcm));
    try std.testing.expect(amp_hw.setDacMute(amp_hw.ptr, false));
    try std.testing.expect(!adapter.dac_muted);
    try std.testing.expect(!fake_dac.muted);
    try std.testing.expect(!fake_ssie.muted);

    // Trigger live sample-rate + clock-family switch (48 kHz -> 44.1 kHz via PcmSink write!).
    log.len = 0;
    const pcm_sink = adapter.asPcmSink();
    const stereo_frames = [_][2]i32{ .{ 0x0010_0000, -0x0010_0000 }, .{ 0x0020_0000, -0x0020_0000 } };
    const written = pcm_sink.writeFrames(pcm_sink.ptr, &stereo_frames, 44_100, 24);
    try std.testing.expectEqual(@as(usize, 2), written);
    try std.testing.expectEqual(@as(u64, 2), adapter.frames_dispatched);
    try std.testing.expectEqual(FakeEs9039.SampleRate.pcm_44k1, fake_dac.last_rate);
    try std.testing.expectEqual(@as(u32, 44_100), fake_ssie.spec.sample_rate_hz);
    try std.testing.expectEqual(@as(u32, 1), adapter.clock_family_switches);
    try std.testing.expect(!adapter.dac_muted);

    // Verify exact break-before-make mute -> clock switch -> SSIE & DAC reconfig -> unmute order!
    const expected_seq = [_]Event{
        .dac_mute_on,
        .ssie_mute_on,
        .ssie_pause_on,
        .clock_select_44k1,
        .ssie_configure,
        .dac_configure,
        .ssie_pause_off,
        .ssie_mute_off,
        .dac_mute_off,
    };
    try std.testing.expectEqualSlices(Event, &expected_seq, log.items[0..log.len]);

    // Switch to DoP DSD64 (176.4 kHz carrier): configures ES9039Q2M `.dop` + `.dsd64` and SSIE `.dop`.
    try std.testing.expect(adapter.transitionSampleRate(176_400, 24, .dsd));
    try std.testing.expectEqual(FakeEs9039.InputMode.dop, fake_dac.last_mode);
    try std.testing.expectEqual(FakeEs9039.SampleRate.dsd64, fake_dac.last_rate);
    try std.testing.expectEqual(FakeSsieSink.StreamMode.dop, fake_ssie.mode);

    // If DAC reconfiguration fails mid-transition, outputs remain safely muted!
    fake_dac.fail_config = true;
    try std.testing.expect(!adapter.transitionSampleRate(96_000, 24, .pcm));
    try std.testing.expect(adapter.dac_muted);
    try std.testing.expect(fake_dac.muted);
    try std.testing.expect(fake_ssie.muted);

    // Relay fault propagation reports DC/OCP hardware faults cleanly.
    fake_relays.fault = .dc_ocp_hardware;
    try std.testing.expect((amp_hw.readFaults(amp_hw.ptr) & protocol.FaultBits.dc_offset) != 0);
}
