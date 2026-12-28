//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single-module archive root of `libra8_hal.a`. Emits option-setting words
//! (`ofs_words.zig`), the Cortex-M85 FPU lowering witness (`fpu_probe.zig`),
//! and the isolated temporary C-ABI compatibility exports (`compat_exports.zig`).
//! Function/data sections (`-ffunction-sections -fdata-sections`) let `--gc-sections`
//! drop any unreferenced unit cleanly without splitting `ra8_hal` into separate
//! `.o` compilation units.

comptime {
    _ = @import("fpu_probe.zig");
    _ = @import("compat_exports.zig");
}
