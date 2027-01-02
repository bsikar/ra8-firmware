//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public umbrella for `fw_os_audio`: always-running Cortex-M33 (`cpu1`)
//! audio Daemon, versioned zero-allocation `fw_rpc` protocol,
//! real `fw_audio` DSP pipeline backend, WAV/DSD/DoP & FLAC/MP3/AAC/Opus
//! streaming decoders, ID3v2/FLAC/CUE metadata parsers, TLV320ADC5120 WAV
//! recorder, dual-oscillator clock bank switcher, DC-offset/underrun watchdog,
//! offline EBU R128 / ReplayGain 2.0 loudness scanner, unified
//! `AudioSessionEngine`, hardware-sink adapter, lock-free mini-player snapshot
//! channel, and `fw_os` `AudioClient`.

const std = @import("std");

pub const protocol = @import("protocol.zig");
pub const queue = @import("queue.zig");
pub const routing = @import("routing.zig");
pub const snapshot = @import("snapshot.zig");
pub const daemon = @import("daemon.zig");
pub const client = @import("client.zig");
pub const dsp_pipeline = @import("dsp_pipeline.zig");
pub const hw_adapter = @import("hw_adapter.zig");
pub const decoder = @import("decoder.zig");
pub const metadata = @import("metadata.zig");
pub const recorder = @import("recorder.zig");
pub const clock_bank = @import("clock_bank.zig");
pub const codec_bridge = @import("codec_bridge.zig");
pub const dc_watchdog = @import("dc_watchdog.zig");
pub const loudness_scan = @import("loudness_scan.zig");
pub const session_engine = @import("session_engine.zig");

// Top-level ergonomic re-exports.
pub const protocol_version = protocol.protocol_version;
pub const PlaybackState = protocol.PlaybackState;
pub const OutputRoute = protocol.OutputRoute;
pub const AmpMode = protocol.AmpMode;
pub const AmpRailLevel = protocol.AmpRailLevel;
pub const DesktopLockout = protocol.DesktopLockout;
pub const EqPreset = protocol.EqPreset;
pub const CrossfeedPreset = protocol.CrossfeedPreset;
pub const LoudnessNormMode = protocol.LoudnessNormMode;
pub const RepeatMode = protocol.RepeatMode;
pub const AudioCodec = protocol.AudioCodec;
pub const ThermalTier = protocol.ThermalTier;
pub const FaultBits = protocol.FaultBits;
pub const AppError = protocol.AppError;

pub const QueueTrack = queue.QueueTrack;
pub const PlaybackQueue = queue.PlaybackQueue;
pub const BookmarkStore = queue.BookmarkStore;
pub const BookmarkEntry = queue.BookmarkEntry;

pub const AmpHardware = routing.AmpHardware;
pub const SafetyInputs = routing.SafetyInputs;
pub const RoutingPolicy = routing.RoutingPolicy;
pub const RouteController = routing.RouteController;
pub const TransitionPhase = routing.TransitionPhase;

pub const AudioStatus = snapshot.AudioStatus;
pub const TelemetrySnapshot = snapshot.TelemetrySnapshot;
pub const SharedSnapshot = snapshot.SharedSnapshot;

pub const AudioPipeline = daemon.AudioPipeline;
pub const DspConfig = daemon.DspConfig;
pub const RenderOutcome = daemon.RenderOutcome;
pub const AudioDaemon = daemon.AudioDaemon;

pub const AudioBackend = client.AudioBackend;
pub const AudioClient = client.AudioClient;

pub const PcmSource = dsp_pipeline.PcmSource;
pub const PcmSink = dsp_pipeline.PcmSink;
pub const SourceRead = dsp_pipeline.SourceRead;
pub const SoftMuteRamp = dsp_pipeline.SoftMuteRamp;
pub const DspMetrics = dsp_pipeline.DspMetrics;
pub const DspAudioPipeline = dsp_pipeline.DspAudioPipeline;

pub const DacControl = hw_adapter.DacControl;
pub const RelayControl = hw_adapter.RelayControl;
pub const PlaybackSinkControl = hw_adapter.PlaybackSinkControl;
pub const ClockFamilySwitchHook = hw_adapter.ClockFamilySwitchHook;
pub const HardwareSinkAdapter = hw_adapter.HardwareSinkAdapter;

pub const ByteReader = decoder.ByteReader;
pub const SliceByteReader = decoder.SliceByteReader;
pub const StreamInfo = decoder.StreamInfo;
pub const AudioDecoder = decoder.AudioDecoder;
pub const DecoderPcmSource = decoder.DecoderPcmSource;
pub const WavDecoder = decoder.WavDecoder;
pub const DsdDecoder = decoder.DsdDecoder;
pub const DsdRate = decoder.DsdRate;
pub const CompressedDecoderHook = decoder.CompressedDecoderHook;

pub const FixedUtf8 = metadata.FixedUtf8;
pub const CoverArtLocation = metadata.CoverArtLocation;
pub const TrackMetadata = metadata.TrackMetadata;
pub const CueEntry = metadata.CueEntry;
pub const CueSheet = metadata.CueSheet;

pub const ByteWriter = recorder.ByteWriter;
pub const SliceByteWriter = recorder.SliceByteWriter;
pub const RecordConfig = recorder.RecordConfig;
pub const CaptureRing = recorder.CaptureRing;
pub const MeterSnapshot = recorder.MeterSnapshot;
pub const AudioRecorder = recorder.AudioRecorder;

pub const ClockFamily = clock_bank.ClockFamily;
pub const ClockHardware = clock_bank.ClockHardware;
pub const ClockPolicy = clock_bank.ClockPolicy;
pub const ClockSwitchPhase = clock_bank.ClockSwitchPhase;
pub const ClockBankController = clock_bank.ClockBankController;

pub const FlacBridge = codec_bridge.FlacBridge;
pub const Mp3Bridge = codec_bridge.Mp3Bridge;
pub const AacBridge = codec_bridge.AacBridge;
pub const OpusBridge = codec_bridge.OpusBridge;

pub const EmergencyRelayHook = dc_watchdog.EmergencyRelayHook;
pub const WatchdogConfig = dc_watchdog.WatchdogConfig;
pub const WatchdogState = dc_watchdog.WatchdogState;
pub const RecoveryDecision = dc_watchdog.RecoveryDecision;
pub const WatchdogTelemetry = dc_watchdog.WatchdogTelemetry;
pub const DcAndUnderrunWatchdog = dc_watchdog.DcAndUnderrunWatchdog;

pub const LoudnessTarget = loudness_scan.LoudnessTarget;
pub const ScanReport = loudness_scan.ScanReport;
pub const LoudnessScanner = loudness_scan.LoudnessScanner;
pub const AlbumScanner = loudness_scan.AlbumScanner;

pub const SessionSafety = session_engine.SessionSafety;
pub const SessionConfig = session_engine.SessionConfig;
pub const StepSummary = session_engine.StepSummary;
pub const AudioSessionEngine = session_engine.AudioSessionEngine;

test "fw_os_audio umbrella references all declarations" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(protocol);
    std.testing.refAllDecls(queue);
    std.testing.refAllDecls(routing);
    std.testing.refAllDecls(snapshot);
    std.testing.refAllDecls(daemon);
    std.testing.refAllDecls(client);
    std.testing.refAllDecls(dsp_pipeline);
    std.testing.refAllDecls(hw_adapter);
    std.testing.refAllDecls(decoder);
    std.testing.refAllDecls(metadata);
    std.testing.refAllDecls(recorder);
    std.testing.refAllDecls(clock_bank);
    std.testing.refAllDecls(codec_bridge);
    std.testing.refAllDecls(dc_watchdog);
    std.testing.refAllDecls(loudness_scan);
    std.testing.refAllDecls(session_engine);
}
