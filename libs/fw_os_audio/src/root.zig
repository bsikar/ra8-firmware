//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public umbrella for `fw_os_audio`: always-running Cortex-M33 (`cpu1`)
//! audiophile Audio Daemon, versioned zero-allocation `fw_rpc` protocol,
//! lock-free mini-player snapshot channel, and `fw_os` `AudioClient`.

const std = @import("std");

pub const protocol = @import("protocol.zig");
pub const queue = @import("queue.zig");
pub const routing = @import("routing.zig");
pub const snapshot = @import("snapshot.zig");
pub const daemon = @import("daemon.zig");
pub const client = @import("client.zig");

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

test "fw_os_audio umbrella references all declarations" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(protocol);
    std.testing.refAllDecls(queue);
    std.testing.refAllDecls(routing);
    std.testing.refAllDecls(snapshot);
    std.testing.refAllDecls(daemon);
    std.testing.refAllDecls(client);
}
