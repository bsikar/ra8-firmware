//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-sink adapter bridging `fw_os_audio.routing.AmpHardware` and
//! `DspAudioPipeline` soft-mute to pure-Zig audio IC drivers (`fw_drv_audio`:
//! ES9039Q2M DAC + Omron K404/K405 / OPA1622 / OPA1656+BUF634A `AmpRelays`).
//!
//! Uses zero-dependency pure-Zig vtables and comptime structural adapters so
//! `libs/os/fw_os_audio` remains 100% standalone while dropping cleanly onto real
//! `fw_drv_audio` drivers at integration time.

const protocol = @import("protocol.zig");
const routing = @import("routing.zig");
const dsp_pipeline = @import("dsp_pipeline.zig");

/// Pure-Zig DAC control trait aligned with `fw_drv_audio.Es9039q2m`.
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
        };
        return .{
            .ptr = @ptrCast(dac),
            .setMute = Bridge.onMute,
            .setAttenHalfDb = Bridge.onAtten,
        };
    }
};

/// Pure-Zig relay and amplifier rail trait aligned with `fw_drv_audio.AmpRelays`.
pub const RelayControl = struct {
    ptr: *anyopaque,
    setOutputRoute: *const fn (ctx: *anyopaque, route: protocol.OutputRoute) bool,
    setAmpRail: *const fn (ctx: *anyopaque, rail: protocol.AmpRailLevel) bool,
    readFaultBits: *const fn (ctx: *anyopaque) u16,
};

/// Coordinates `DacControl`, `RelayControl`, and `DspAudioPipeline` soft-mute so
/// every break-before-make relay switch ramps PCM smoothly to zero before the
/// hardware DAC mutes and relays toggle.
pub const HardwareSinkAdapter = struct {
    dac: DacControl,
    relays: RelayControl,
    dsp: ?*dsp_pipeline.DspAudioPipeline = null,
    last_atten_half_db: u8 = 40,
    last_sample_rate_hz: u32 = 48_000,
    last_bit_depth: u8 = 24,
    dac_muted: bool = true,
    active_route: protocol.OutputRoute = .se_3_5mm,
    active_rail: protocol.AmpRailLevel = .off,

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

    /// Synchronizes DAC 0.5 dB attenuation register with `AudioDaemon` volume.
    pub fn syncVolumeHalfDb(self: *HardwareSinkAdapter, volume_half_db: i16) bool {
        const atten = DacControl.halfDbToAtten(volume_half_db);
        self.last_atten_half_db = atten;
        return self.dac.setAttenHalfDb(self.dac.ptr, atten);
    }

    /// Synchronizes DAC sample-rate and bit-depth registers on format changes.
    pub fn syncFormat(
        self: *HardwareSinkAdapter,
        sample_rate_hz: u32,
        bit_depth: u8,
        codec: protocol.AudioCodec,
    ) bool {
        self.last_sample_rate_hz = sample_rate_hz;
        self.last_bit_depth = bit_depth;
        if (self.dac.configureFormat) |cfg_fn| {
            return cfg_fn(self.dac.ptr, sample_rate_hz, bit_depth, codec);
        }
        return true;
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

    fn onSetDacMute(ctx: *anyopaque, muted: bool) bool {
        const self: *HardwareSinkAdapter = @ptrCast(@alignCast(ctx));
        if (self.dsp) |pipe| {
            pipe.setHardwareMute(muted);
        }
        const ok = self.dac.setMute(self.dac.ptr, muted);
        if (ok) self.dac_muted = muted;
        return ok;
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
};
