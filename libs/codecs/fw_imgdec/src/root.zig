//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module entry point for `fw_imgdec`.

const impl = @import("fw_imgdec.zig");

pub const abi = impl.abi;
pub const codec = impl.codec;
pub const codec_backend = impl.codec_backend;
pub const bindCodec = impl.bindCodec;
pub const arena = impl.arena;
pub const dims = impl.dims;
pub const fabric = impl.fabric;
pub const mux = impl.mux;
pub const name = impl.name;
pub const scratch = impl.scratch;
pub const sniff = impl.sniff;
pub const vocab = impl.vocab;

pub const Caps = impl.Caps;
pub const Req = impl.Req;
pub const Image = impl.Image;
pub const Geom = impl.Geom;
pub const Iface = impl.Iface;
pub const CapsFn = impl.CapsFn;
pub const DecodeFn = impl.DecodeFn;
pub const Handle = impl.Handle;
pub const Name = impl.Name;
pub const Scratch = impl.Scratch;
pub const Mux = impl.Mux;
pub const mux_max = impl.mux_max;
pub const Limits = impl.Limits;
pub const Err = impl.Err;
pub const Format = impl.Format;
pub const Pixel = impl.Pixel;
pub const arena_ops = impl.arena_ops;
pub const pixelBytes = impl.pixelBytes;
pub const sniffBytes = impl.sniffBytes;
pub const probeDims = impl.probeDims;
pub const scratchCarve = impl.scratchCarve;
pub const dimsCode = impl.dimsCode;
pub const c_abi = impl.c_abi;
