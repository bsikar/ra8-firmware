//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed pure-Zig module facade for `fw_rabook_import` (no `export fn`, no `extern fn`).

pub const t = @import("rabook_import_types");
pub const core = @import("rabook_import.zig");
pub const compiler = @import("rabook_import_compiler.zig").For(t.rabookCompileFromEpubPure);

pub const priv_rabook_import_crc_stream = core.priv_rabook_import_crc_stream;
pub const rabook_import_crc_stream_test = core.rabook_import_crc_stream_test;
pub const rabook_import_open = core.rabook_import_open;
pub const rabook_import_compile_adapter = compiler.rabook_import_compile_adapter;
pub const rabook_import_compile_adapter_m33 = compiler.rabook_import_compile_adapter_m33;
