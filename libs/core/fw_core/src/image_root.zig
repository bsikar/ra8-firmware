//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the SINGLE archive a freestanding image links: the libc subset of
//! `freestanding_root.zig` and the ordinary `ra8_*` ports of `root.zig`, in
//! one artifact named `fw_core`.
//!
//! The split those two roots describe is a HOST concern. A host test binary
//! already has a real libc, so bare `memcpy` / `strlen` cannot ride in the
//! archive it links, and the two roots keep them apart. An image has no libc
//! at all: it needs the bare names AND the ports, and nothing it links
//! defines either of them twice.
//!
//! The split is also UNREACHABLE from an image, which is what this file is
//! really for. Freestanding image builds
//! names a cross-built archive `lib<lib>.a`, so
//! a freestanding link can only ever fetch
//! `libfw_core.a`. Under the host split that is the freestanding half alone,
//! so an image asking fw_core for anything else linked against a missing
//! symbol. Composing one archive here keeps that helper, and every existing
//! caller of it, unchanged.

comptime {
    _ = @import("freestanding_unit");
    _ = @import("pin_validator_unit");
    _ = @import("time_interface_systick_unit");
    _ = @import("time_unit");
    _ = @import("log_unit");
    _ = @import("decomp_unit");
    _ = @import("crashlog_unit");
    _ = @import("error_sink");
    _ = @import("infrastructure_unit");
    _ = @import("sbrk_trap_unit");
    _ = @import("boot_region_unit");
    _ = @import("secure_unit");
}
