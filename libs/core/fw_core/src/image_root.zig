//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding runtime primitives root (`freestanding_unit`: compiler-rt
//! builtins `memcpy`, `memset`, `memmove`, `memcmp`, `strlen`, `__errno`,
//! `__aeabi_*`).

comptime {
    _ = @import("freestanding_unit");
}
