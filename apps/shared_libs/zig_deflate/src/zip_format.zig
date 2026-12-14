//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! PKWARE ZIP wire-format constants, structs, and bounded error types.
//! Freestanding, zero-heap.

const std = @import("std");
const deflate = @import("deflate.zig");
const inflate = @import("inflate.zig");

pub const sig_local_file_header: u32 = 0x0403_4B50;
pub const sig_data_descriptor: u32 = 0x0807_4B50;
pub const sig_central_dir_header: u32 = 0x0201_4B50;
pub const sig_eocd: u32 = 0x0605_4B50;
pub const sig_zip64_eocd_locator: u32 = 0x0706_4B50;

pub const local_header_size: usize = 30;
pub const central_dir_header_size: usize = 46;
pub const eocd_min_size: usize = 22;
pub const data_descriptor_size: usize = 16;
pub const max_eocd_search: usize = eocd_min_size + 65535;

pub const version_made_by_default: u16 = 20; // PKZIP 2.0 (DEFLATE)
pub const version_needed_store: u16 = 10;
pub const version_needed_deflate: u16 = 20;

pub const Method = enum(u16) {
    store = 0,
    deflate = 8,
    _,
};

pub const Flags = struct {
    pub const encrypted: u16 = 1 << 0;
    pub const data_descriptor: u16 = 1 << 3;
    pub const utf8: u16 = 1 << 11;
};

pub const IoError = error{
    IoFailed,
    ShortRead,
};

pub const ZipError = IoError || inflate.InflateError || deflate.DeflateError || error{
    TruncatedArchive,
    EocdNotFound,
    MultiDiskUnsupported,
    Zip64Unsupported,
    InvalidSignature,
    CorruptHeader,
    EncryptedUnsupported,
    UnsupportedMethod,
    Crc32Mismatch,
    SizeMismatch,
    EntryNotFound,
    NameTooLong,
    ScratchTooSmall,
    TooManyEntries,
    EntryTooLarge,
    CommentTooLong,
    StreamActive,
    NoActiveStream,
    MissingDeflater,
    ArchiveFinished,
};

/// Metadata describing one entry from the ZIP Central Directory.
pub const EntryInfo = struct {
    index: u16,
    version_made_by: u16,
    version_needed: u16,
    flags: u16,
    method: Method,
    dos_time: u16,
    dos_date: u16,
    crc32: u32,
    compressed_size: u64,
    uncompressed_size: u64,
    external_attrs: u32,
    local_header_offset: u64,
    corrupt_zip64: bool = false,
    name: []const u8,

    pub fn isDirectory(self: EntryInfo) bool {
        return self.name.len > 0 and self.name[self.name.len - 1] == '/';
    }

    pub fn hasDataDescriptor(self: EntryInfo) bool {
        return (self.flags & Flags.data_descriptor) != 0;
    }
};

pub inline fn readU16Le(buf: []const u8, off: usize) u16 {
    return std.mem.readInt(u16, buf[off..][0..2], .little);
}

pub inline fn readU32Le(buf: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, buf[off..][0..4], .little);
}

pub inline fn writeU16Le(buf: []u8, off: usize, val: u16) void {
    std.mem.writeInt(u16, buf[off..][0..2], val, .little);
}

pub inline fn writeU32Le(buf: []u8, off: usize, val: u32) void {
    std.mem.writeInt(u32, buf[off..][0..4], val, .little);
}
