//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Zig Ethos-U55 NPU & minimal `.tflite` FlatBuffer runner.
//! Zero dynamic allocation; designed to retire TFLite-Micro, FlatBuffers,
//! gemmlowp, ruy, and `ra8_ethosu_kernel`.

pub const version = "0.1.0";

pub const flatbuffer = @import("flatbuffer.zig");
pub const tflite = @import("tflite.zig");
pub const vela = @import("vela.zig");
pub const mmio = @import("mmio.zig");
pub const quant = @import("quant.zig");
pub const ops = @import("ops.zig");
pub const runner = @import("runner.zig");

/// Returns whether the Ethos-U55 NPU backend is available on this target.
pub fn ethosuAvailable(has_hardware_npu: bool) bool {
    return has_hardware_npu;
}
