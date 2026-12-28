//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compatibility module re-exporting `root.zig`.

const root = @import("root.zig");
pub const core = root.core;
pub const fixture = root.fixture;
pub const Scratch = root.Scratch;
pub const Dec = root.Dec;
pub const Dimensions = root.Dimensions;
pub const Error = root.Error;
pub const max_dim = root.max_dim;
pub const bytes_per_px = root.bytes_per_px;
pub const getInfo = root.getInfo;
pub const decodeRgba = root.decodeRgba;
pub const getInfoCode = root.getInfoCode;
pub const decodeRgbaCode = root.decodeRgbaCode;
pub const toErrCode = root.toErrCode;
pub const bindImgdec = root.bindImgdec;
