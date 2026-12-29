//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig facade over `freestanding.zig` (zero `@extern`, zero host `.a`).

const fs = @import("freestanding_unit");

pub const rand_max: c_int = 0x7FFF_FFFF;

pub const memset = fs.memset;
pub const memcpy = fs.memcpy;
pub const memmove = fs.memmove;
pub const memcmp = fs.memcmp;
pub const memchr = fs.memchr;
pub const strlen = fs.strlen;
pub const strnlen = fs.strnlen;
pub const strcmp = fs.strcmp;
pub const strncmp = fs.strncmp;
pub const strchr = fs.strchr;
pub const strrchr = fs.strrchr;
pub const strstr = fs.strstr;
pub const strcpy = fs.strcpy;
pub const strncpy = fs.strncpy;
pub const abs = fs.abs;
pub const srand = fs.srand;
pub const rand = fs.rand;
