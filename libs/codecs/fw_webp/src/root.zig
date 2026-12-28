//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module entry point for `fw_webp`.

const impl = @import("fw_webp.zig");
const adapter = @import("fw_webp_imgdec.zig");
const imgdec = @import("fw_imgdec");

pub const core = impl.core;
pub const fixture = impl.fixture;
pub const Scratch = imgdec.Scratch;
pub const Dec = imgdec.Handle;
pub const Dimensions = impl.Dimensions;
pub const Error = impl.Error;
pub const max_dim = impl.max_dim;
pub const bytes_per_px = impl.bytes_per_px;

pub const getInfo = impl.getInfo;
pub const decodeRgba = impl.decodeRgba;
pub const getInfoCode = impl.getInfoCode;
pub const decodeRgbaCode = impl.decodeRgbaCode;
pub const toErrCode = impl.toErrCode;
pub const bindImgdec = adapter.bind;
