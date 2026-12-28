//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compatibility re-export of `root.zig`.

const root = @import("root.zig");
pub const dec = root.dec;
pub const enc = root.enc;
pub const imgdec_adapter = root.imgdec_adapter;
pub const Error = root.Error;
pub const Dimensions = root.Dimensions;
pub const BitReader = root.BitReader;
pub const Htab = root.Htab;
pub const PullFn = root.PullFn;
pub const GeomFn = root.GeomFn;
pub const RowsFn = root.RowsFn;
pub const decodeSlice = root.decodeSlice;
pub const probeDimensions = root.probeDimensions;
pub const decodeCode = root.decodeCode;
pub const decodeStripesCode = root.decodeStripesCode;
pub const getDimensionsCode = root.getDimensionsCode;
pub const encodeCode = root.encodeCode;
pub const bindImgdec = root.bindImgdec;
pub const brGetBits = root.brGetBits;
pub const htabBuild = root.htabBuild;
pub const htabDecode = root.htabDecode;
pub const decode = root.decode;
pub const decodeStripes = root.decodeStripes;
pub const getDimensions = root.getDimensions;
pub const encode = root.encode;
pub const imgdecBind = root.imgdecBind;
pub const abi = root.abi;
