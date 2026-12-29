//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for `respAbi`: record the co-processor's verdict on one
//! request in the link's fault slot and translate it into the RA8 error
//! domain. Every response extractor ends here. The rest of the RPC layer
//! stays in C for now (RA8FW-644).

const Err = @import("abi_err.zig");
const header = @import("c6link_rpc_api.zig");

const c = header.c;

/// The ESP-IDF general error values the co-processor puts on the wire. These
/// are ESP-IDF's published numbers, so they never move under us.
const EspErr = struct {
    const no_mem: i32 = 0x101;
    const invalid_arg: i32 = 0x102;
    const invalid_state: i32 = 0x103;
    const invalid_size: i32 = 0x104;
    const not_found: i32 = 0x105;
    const not_supported: i32 = 0x106;
    const timeout: i32 = 0x107;
    const invalid_response: i32 = 0x108;
    const invalid_crc: i32 = 0x109;
    const not_allowed: i32 = 0x10D;
};

/// The closest RA8 error for a nonzero ESP status. Actionable general
/// failures keep their meaning; `invalid_response`, component-specific codes
/// and anything unknown become `protocol_error` (the raw value stays in the
/// fault slot for anyone who needs it).
fn remoteError(response: i32) c.Ra8Err {
    return switch (response) {
        EspErr.no_mem => Err.no_mem,
        EspErr.invalid_arg => Err.invalid_arg,
        EspErr.invalid_state => Err.invalid_state,
        EspErr.invalid_size => Err.invalid_size,
        EspErr.not_found => Err.not_found,
        EspErr.not_supported => Err.not_supported,
        EspErr.timeout => Err.timeout,
        EspErr.invalid_crc => Err.checksum_mismatch,
        EspErr.not_allowed => Err.access_denied,
        else => Err.protocol_error,
    };
}

/// `respAbi`: a null link is `null_ptr`. A nonzero `resp` names
/// `rpc_id` and `resp` in the fault slot and returns the mapped error; zero
/// clears the slot and returns `ok`.
/// Record the co-processor's verdict directly without crossing the C ABI.
pub fn record(link: *c.Link, rpc_id: u32, resp: i32) c.Ra8Err {
    if (resp != 0) {
        link.fault.rpc_id = rpc_id;
        link.fault.resp = resp;
        return remoteError(resp);
    }
    link.fault.rpc_id = 0;
    link.fault.resp = 0;
    return Err.ok;
}

pub fn respAbi(link: ?*c.Link, rpc_id: u32, resp: i32) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    return record(handle, rpc_id, resp);
}

test {
    @import("std").testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const std = @import("std");
    const resp_abi = abi_self;

    const Code = struct {
        pub const ok: u16 = 0;
        pub const no_mem: u16 = 0x102;
        pub const invalid_arg: u16 = 0x103;
        pub const invalid_state: u16 = 0x104;
        pub const invalid_size: u16 = 0x105;
        pub const not_found: u16 = 0x106;
        pub const not_supported: u16 = 0x107;
        pub const timeout: u16 = 0x108;
        pub const access_denied: u16 = 0x112;
        pub const protocol_error: u16 = 0x406;
        pub const checksum_mismatch: u16 = 0x502;
        pub const null_ptr: u16 = 0x504;
    };

    const Mapping = struct { esp: i32, ra8: u16 };

    const mappings = [_]Mapping{
        .{ .esp = 0x101, .ra8 = Code.no_mem },
        .{ .esp = 0x102, .ra8 = Code.invalid_arg },
        .{ .esp = 0x103, .ra8 = Code.invalid_state },
        .{ .esp = 0x104, .ra8 = Code.invalid_size },
        .{ .esp = 0x105, .ra8 = Code.not_found },
        .{ .esp = 0x106, .ra8 = Code.not_supported },
        .{ .esp = 0x107, .ra8 = Code.timeout },
        .{ .esp = 0x108, .ra8 = Code.protocol_error },
        .{ .esp = 0x109, .ra8 = Code.checksum_mismatch },
        .{ .esp = 0x10D, .ra8 = Code.access_denied },
        .{ .esp = -1, .ra8 = Code.protocol_error },
        .{ .esp = 0x3009, .ra8 = Code.protocol_error },
    };

    test "each nonzero status maps to its RA8 error and names the request" {
        var link: c.Link = .{};
        for (mappings) |m| {
            link.fault = .{ .rpc_id = 0, .resp = 0 };
            try std.testing.expectEqual(m.ra8, resp_abi.respAbi(&link, 300, m.esp));
            try std.testing.expectEqual(@as(u32, 300), link.fault.rpc_id);
            try std.testing.expectEqual(m.esp, link.fault.resp);
        }
    }

    test "a zero verdict clears an earlier fault" {
        var link: c.Link = .{};
        link.fault = .{ .rpc_id = 77, .resp = 0x103 };
        try std.testing.expectEqual(Code.ok, resp_abi.respAbi(&link, 300, 0));
        try std.testing.expectEqual(@as(u32, 0), link.fault.rpc_id);
        try std.testing.expectEqual(@as(i32, 0), link.fault.resp);
    }

    test "a null link is null_ptr" {
        try std.testing.expectEqual(Code.null_ptr, resp_abi.respAbi(null, 300, 0x101));
    }
};
