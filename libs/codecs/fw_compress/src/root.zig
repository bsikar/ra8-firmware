//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module entry point for `fw_compress`.

const impl = @import("compress.zig");

pub const Error = impl.Error;
pub const Ra8Err = impl.Ra8Err;
pub const scratch_bytes = impl.scratch_bytes;
pub const scratch_align = impl.scratch_align;
pub const ra8_compress_scratch_bytes = impl.ra8_compress_scratch_bytes;
pub const scratchSize = impl.scratchSize;
pub const compress = impl.compress;
pub const compressZlib = impl.compressZlib;
pub const decompress = impl.decompress;
pub const decompressWith = impl.decompressWith;
pub const toErrCode = impl.toErrCode;
pub const abi = impl.abi;
pub const compressRawAbi = impl.compressRawAbi;
pub const decompressRawAbi = impl.decompressRawAbi;

test {
    _ = impl;
}
