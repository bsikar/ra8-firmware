//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `.fwapp` setup example (RA8FW-1224): the whole pack, sign, verify and
//! gate path in one file, so a new module author can read the steps in order
//! before wiring their own module into the build graph.
//!
//! 1. A module binary carries a 48-byte RMOD header the packer reads: magic
//!    `RMOD`, code/data/bss sizes, `entry_offset`, `stack_size`, and relocation
//!    count.
//! 2. The caller supplies the identity the binary cannot say about itself:
//!    `app_id`, `display_name` and the capability set. Capabilities are the
//!    permissions the host grants or withholds at load.
//! 3. `module_pack.packModule` writes the fixed header, appends the module
//!    image and signs the whole thing with Ed25519. The test key is public
//!    on purpose (see libs/fw_app/tools/test_key.zig): it proves the path,
//!    never provenance.
//! 4. The gate (`gate.verify`) parses the header, checks the signature over
//!    the signed span and applies the host's grant: a capability the app
//!    declared but the host withheld is a refusal, never a silent downgrade.
//!
//! The build graph's version of these steps is tests/zig_build_graph/
//! fwapp_pack.zig (add, addCheck) and its verify test is fwapp_check.zig,
//! which runs against the real arm/mod_hello_m33.fwapp the build installs.
//! Unit tests verifying this walkthrough live in tests/zig_build_graph/fwapp_setup_test.zig.

const std = @import("std");
const module_pack = @import("module_pack");
const test_key = @import("test_key");

const pack = module_pack.packer;
const gate = pack.gate;
const appimg = gate.image;
const preamble = module_pack.preamble;
const Ed25519 = std.crypto.sign.Ed25519;

/// The example module image: filler code over the 16-word preamble. The
/// shell entry sits 0x228 bytes in and the start stack is 0x400, the same
/// shape module_pack_test.zig signs with.
pub const image_len: usize = 0x2D4;

/// The example identity: display and storage, no network, the grant an
/// offline e-reader app asks for. `fwapp_pack` takes the same three fields
/// on its command line.
pub const identity: module_pack.Identity = .{
    .app_id = test_key.app_id,
    .display_name = test_key.display_name,
    .capabilities = appimg.Capability.display | appimg.Capability.storage,
};

pub fn module() [image_len]u8 {
    var bytes: [image_len]u8 = @splat(0x5A);
    const code_size: u32 = @intCast(image_len - preamble.Header.bytes);
    @memset(bytes[0..preamble.Header.bytes], 0);
    std.mem.writeInt(u32, bytes[preamble.Header.off_magic..][0..4], preamble.id, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_code_size..][0..4], code_size, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_data_size..][0..4], 0, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_bss_size..][0..4], 0x9C, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_entry_offset..][0..4], 0x228, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_stack_size..][0..4], 0x400, .little);
    std.mem.writeInt(u32, bytes[preamble.Header.off_reloc_count..][0..4], 0, .little);
    return bytes;
}

/// Deterministic test-only keypair for the host setup walkthrough.
/// Restricted at comptime to test builds so `test_key.zig` (seed `0x24` x 32)
/// can never be linked into production firmware (RA8FW-1901).
pub fn keyPair() !Ed25519.KeyPair {
    if (comptime !@import("builtin").is_test) {
        @compileError("fwapp_setup_hello pins libs/fw_app/tools/test_key.zig and is restricted to host unit tests");
    }
    return Ed25519.KeyPair.generateDeterministic(test_key.seed);
}

/// The load-time step a Module Manager runs: verify against the host's
/// grant. `grant` is the capability mask this host is willing to hand out.
pub fn admit(bytes: []const u8, key_pair: Ed25519.KeyPair, grant: u32) gate.Error!appimg.Header {
    const public_key = key_pair.public_key.toBytes();
    return gate.verify(pack.hostBackend(&public_key, grant), bytes);
}

pub fn expectRefused(bytes: []const u8, key_pair: Ed25519.KeyPair, grant: u32) !void {
    if (admit(bytes, key_pair, grant)) |_| return error.TestUnexpectedResult else |_| {}
}
