//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module entry point for `fw_unarch`.

const impl = @import("unarch.zig");
pub const deflate = impl.deflate;
pub const io = impl.io;
pub const tar = impl.tar;
pub const tar_fields = impl.tar_fields;
pub const gzip = impl.gzip;
pub const xz = impl.xz;
pub const xz_pool = impl.xz_pool;
pub const err = impl.err;
pub const Limits = impl.Limits;
pub const Budget = impl.Budget;
pub const tar_type_file = impl.tar_type_file;
pub const tar_type_dir = impl.tar_type_dir;
pub const tar_type_pax = impl.tar_type_pax;
pub const tar_type_meta = impl.tar_type_meta;
pub const tar_type_longname = impl.tar_type_longname;
pub const tar_type_other = impl.tar_type_other;
pub const xz_state_reserve = impl.xz_state_reserve;
pub const Mem = impl.Mem;
pub const ReadFn = impl.ReadFn;
pub const Tar = impl.Tar;
pub const TarEntry = impl.TarEntry;
pub const XzStream = impl.XzStream;
pub const c_abi = impl.c_abi;
pub const memRead = impl.memRead;
pub const tarProbe = impl.tarProbe;
pub const tarOpen = impl.tarOpen;
pub const tarNext = impl.tarNext;
pub const tarRead = impl.tarRead;
pub const gzipMagic = impl.gzipMagic;
pub const gzipUnwrap = impl.gzipUnwrap;
pub const xzMagic = impl.xzMagic;
pub const xzUnwrap = impl.xzUnwrap;
pub const xzPoolInstall = impl.xzPoolInstall;
pub const xzPoolReset = impl.xzPoolReset;
pub const xzPoolUsed = impl.xzPoolUsed;
