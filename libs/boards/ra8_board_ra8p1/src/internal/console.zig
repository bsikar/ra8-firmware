//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Debug-UART console policy: the init ordering, the PCLKA floor, the
//! initialized gate, and the bounded polled drain. Generic over the SCI seam so
//! the policy is exercised on the host without an MCU.
//!
//! The console sits on SCI8 with PD02 -> TXD8 and PD03 -> RXD8 (provisional,
//! mirrored from the EK-RA8D2 J-Link OB VCOM). SCI_B's baud generator is
//! clocked from PCLKA (chip HUM R01UH1064EJ Ch 38).

/// Re-exported so a test rooted at this file reaches the shared vocabulary
/// without pulling `vocab.zig` into a second module of the same binary.
pub const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Pin = vocab.Pin;

/// Fixed console wiring (`ra8_board_uart_*` enums in the public header).
pub const Wiring = struct {
    pub const sci_channel: u8 = 8;
    pub const pin_txd: u16 = Pin.pack(13, 2);
    pub const pin_rxd: u16 = Pin.pack(13, 3);
    pub const pin_rts: u16 = Pin.pack(13, 4);
    pub const pin_cts: u16 = Pin.pack(13, 5);
    pub const psel_sci_async: u8 = 0x04;
    pub const clock_id_pclka: u8 = 3;

    /// Before `ra8_cgc_init()` brings the PLL up the chip sits on MOCO
    /// (~8 MHz), far too low for a usable 115200 divisor. This floor sits above
    /// MOCO and below any sane post-PLL PCLKA.
    pub const min_pclka_hz: u32 = 16_000_000;
};

/// SCI framing the console asks for: 8N1 at the caller's baud.
pub const Framing = struct {
    pub const data_8: u8 = 8;
    pub const parity_none: u8 = 0;
    pub const stop_1: u8 = 0;
};

/// Console over a seam that supplies the clock read, the PFS routes and the
/// SCI channel. `Sci` must expose `pclkaHz`, `route`, `init`, `writePolling`,
/// `getc` and `flush`, each returning an `ra8_err_t` code.
pub fn Console(comptime Sci: type) type {
    return struct {
        const Self = @This();

        initialized: bool = false,

        /// Bring the console up: read PCLKA, refuse a pre-PLL clock, route the
        /// pins, then configure the channel. The gate only opens once the
        /// channel is configured.
        pub fn init(self: *Self, baud: u32) vocab.ErrCode {
            if (baud == 0) return Err.invalid_arg;

            // Read PCLKA at runtime so the BRR tracks whatever CGC tree the
            // application settled on, instead of an assumed constant (the
            // classic 2x-too-fast UART bug).
            var pclka_hz: u32 = 0;
            const clock_err = Sci.pclkaHz(&pclka_hz);
            if (clock_err != Err.ok) return clock_err;
            if (pclka_hz < Wiring.min_pclka_hz) return Err.not_initialized;

            const txd_err = Sci.route(Wiring.pin_txd, Wiring.psel_sci_async, "ra8_board.uart.console.txd");
            if (txd_err != Err.ok) return txd_err;
            const rxd_err = Sci.route(Wiring.pin_rxd, Wiring.psel_sci_async, "ra8_board.uart.console.rxd");
            if (rxd_err != Err.ok) return rxd_err;

            const init_err = Sci.init(Wiring.sci_channel, baud, pclka_hz);
            if (init_err != Err.ok) return init_err;

            self.initialized = true;
            return Err.ok;
        }

        /// Blocking write. An empty write is a no-op, checked before the buffer
        /// so a null/zero pair is accepted the way the C entry point was.
        pub fn write(self: *const Self, data: ?[*]const u8, len: usize) vocab.ErrCode {
            if (len == 0) return Err.ok;
            const bytes = data orelse return Err.invalid_arg;
            if (!self.initialized) return Err.not_initialized;
            return Sci.writePolling(Wiring.sci_channel, bytes[0..len]);
        }

        /// Non-blocking drain: pull bytes while the channel has them, stop the
        /// moment it reports none. `cap` bounds the loop (NASA Rule 2).
        pub fn read(self: *const Self, out: ?[*]u8, cap: usize, out_len: ?*usize) vocab.ErrCode {
            const written = out_len orelse return Err.invalid_arg;
            written.* = 0;
            if (cap == 0) return Err.ok;
            const buf = out orelse return Err.invalid_arg;
            if (!self.initialized) return Err.not_initialized;

            for (buf[0..cap]) |*slot| {
                var byte: u8 = 0;
                if (Sci.getc(Wiring.sci_channel, &byte) != Err.ok) return Err.ok;
                slot.* = byte;
                written.* += 1;
            }
            return Err.ok;
        }

        /// Spin until the channel has drained, so a panic handler can get its
        /// failure log out before WFI gates the SCI clock.
        pub fn flush(self: *const Self) vocab.ErrCode {
            if (!self.initialized) return Err.not_initialized;
            return Sci.flush(Wiring.sci_channel);
        }
    };
}

test "init rejects a zero baud before touching the clock" {
    var console = freshConsole();
    try std.testing.expectEqual(Err.invalid_arg, console.init(0));
    try std.testing.expectEqual(@as(usize, 0), fake.state.init_count);
    try std.testing.expect(!console.initialized);
}

const sci_fake = struct {
    /// Construct the scripted SCI test double against `vocab`.
    pub fn For(comptime V: type) type {
        const VErr = V.Err;
        const ErrCode = V.ErrCode;

        return struct {
            /// Scripted state. One instance per test; reset with `clear`.
            pub const state = struct {
                pub var pclka_hz: u32 = 100_000_000;
                pub var pclka_err: ErrCode = VErr.ok;
                pub var route_err: ErrCode = VErr.ok;
                pub var init_err: ErrCode = VErr.ok;

                pub var routed: [2]u16 = .{ 0, 0 };
                pub var routed_count: usize = 0;
                pub var init_baud: u32 = 0;
                pub var init_pclk_hz: u32 = 0;
                pub var init_count: usize = 0;
                pub var written: usize = 0;
                pub var flushes: usize = 0;

                /// Bytes `getc` hands out, oldest first; it reports empty past the end.
                pub var rx: []const u8 = &.{};
                pub var rx_pos: usize = 0;

                pub fn clear() void {
                    pclka_hz = 100_000_000;
                    pclka_err = VErr.ok;
                    route_err = VErr.ok;
                    init_err = VErr.ok;
                    routed = .{ 0, 0 };
                    routed_count = 0;
                    init_baud = 0;
                    init_pclk_hz = 0;
                    init_count = 0;
                    written = 0;
                    flushes = 0;
                    rx = &.{};
                    rx_pos = 0;
                }
            };

            pub fn pclkaHz(out_hz: *u32) ErrCode {
                if (state.pclka_err != VErr.ok) return state.pclka_err;
                out_hz.* = state.pclka_hz;
                return VErr.ok;
            }

            pub fn route(pin: u16, psel: u8, owner: []const u8) ErrCode {
                _ = psel;
                _ = owner;
                if (state.route_err != VErr.ok) return state.route_err;
                if (state.routed_count < state.routed.len) state.routed[state.routed_count] = pin;
                state.routed_count += 1;
                return VErr.ok;
            }

            pub fn init(channel: u8, baud: u32, pclk_hz: u32) ErrCode {
                _ = channel;
                if (state.init_err != VErr.ok) return state.init_err;
                state.init_baud = baud;
                state.init_pclk_hz = pclk_hz;
                state.init_count += 1;
                return VErr.ok;
            }

            pub fn writePolling(channel: u8, data: []const u8) ErrCode {
                _ = channel;
                state.written += data.len;
                return VErr.ok;
            }

            pub fn getc(channel: u8, out_byte: *u8) ErrCode {
                _ = channel;
                if (state.rx_pos >= state.rx.len) return VErr.invalid_arg;
                out_byte.* = state.rx[state.rx_pos];
                state.rx_pos += 1;
                return VErr.ok;
            }

            pub fn flush(channel: u8) ErrCode {
                _ = channel;
                state.flushes += 1;
                return VErr.ok;
            }
        };
    }
};

const std = @import("std");
const fake = sci_fake.For(vocab);

const TestConsole = Console(fake);

fn freshConsole() TestConsole {
    fake.state.clear();
    return .{};
}

test "init refuses a pre-pll pclka" {
    var console = freshConsole();
    fake.state.pclka_hz = Wiring.min_pclka_hz - 1;
    try std.testing.expectEqual(Err.not_initialized, console.init(115200));
    try std.testing.expectEqual(@as(usize, 0), fake.state.routed_count);
    try std.testing.expect(!console.initialized);
}

test "init accepts exactly the floor" {
    var console = freshConsole();
    fake.state.pclka_hz = Wiring.min_pclka_hz;
    try std.testing.expectEqual(Err.ok, console.init(115200));
    try std.testing.expectEqual(Wiring.min_pclka_hz, fake.state.init_pclk_hz);
}

test "init routes txd then rxd and hands the live pclka to the channel" {
    var console = freshConsole();
    try std.testing.expectEqual(Err.ok, console.init(115200));
    try std.testing.expectEqual(@as(usize, 2), fake.state.routed_count);
    try std.testing.expectEqual(Wiring.pin_txd, fake.state.routed[0]);
    try std.testing.expectEqual(Wiring.pin_rxd, fake.state.routed[1]);
    try std.testing.expectEqual(@as(u32, 115200), fake.state.init_baud);
    try std.testing.expectEqual(@as(u32, 100_000_000), fake.state.init_pclk_hz);
    try std.testing.expect(console.initialized);
}

test "a failed route leaves the gate shut and never configures the channel" {
    var console = freshConsole();
    fake.state.route_err = Err.invalid_arg;
    try std.testing.expectEqual(Err.invalid_arg, console.init(115200));
    try std.testing.expectEqual(@as(usize, 0), fake.state.init_count);
    try std.testing.expect(!console.initialized);
}

test "a failed channel init leaves the gate shut" {
    var console = freshConsole();
    fake.state.init_err = Err.invalid_arg;
    try std.testing.expectEqual(Err.invalid_arg, console.init(115200));
    try std.testing.expect(!console.initialized);
}

test "a clock read failure is returned as-is" {
    var console = freshConsole();
    fake.state.pclka_err = Err.not_initialized;
    try std.testing.expectEqual(Err.not_initialized, console.init(115200));
}

test "an empty write is a no-op even with no buffer and no init" {
    var console = freshConsole();
    try std.testing.expectEqual(Err.ok, console.write(null, 0));
    try std.testing.expectEqual(Err.invalid_arg, console.write(null, 1));
    try std.testing.expectEqual(@as(usize, 0), fake.state.written);
}

test "write and flush refuse to drive an unconfigured channel" {
    var console = freshConsole();
    const byte: u8 = 'x';
    try std.testing.expectEqual(Err.not_initialized, console.write(@ptrCast(&byte), 1));
    try std.testing.expectEqual(Err.not_initialized, console.flush());
    try std.testing.expectEqual(@as(usize, 0), fake.state.flushes);
}

test "write forwards the whole slice once up" {
    var console = freshConsole();
    try std.testing.expectEqual(Err.ok, console.init(115200));
    const msg = "hello";
    try std.testing.expectEqual(Err.ok, console.write(msg.ptr, msg.len));
    try std.testing.expectEqual(@as(usize, 5), fake.state.written);
    try std.testing.expectEqual(Err.ok, console.flush());
    try std.testing.expectEqual(@as(usize, 1), fake.state.flushes);
}

test "read validates its out_len before anything else" {
    var console = freshConsole();
    var buf: [4]u8 = undefined;
    try std.testing.expectEqual(Err.invalid_arg, console.read(&buf, buf.len, null));
}

test "read zeroes out_len and accepts a zero cap with no buffer" {
    var console = freshConsole();
    var len: usize = 7;
    try std.testing.expectEqual(Err.ok, console.read(null, 0, &len));
    try std.testing.expectEqual(@as(usize, 0), len);
    try std.testing.expectEqual(Err.invalid_arg, console.read(null, 1, &len));
}

test "read refuses an unconfigured channel" {
    var console = freshConsole();
    var buf: [4]u8 = undefined;
    var len: usize = 0;
    try std.testing.expectEqual(Err.not_initialized, console.read(&buf, buf.len, &len));
}

test "read drains what is available and stops" {
    var console = freshConsole();
    try std.testing.expectEqual(Err.ok, console.init(115200));
    fake.state.rx = "ab";
    var buf: [4]u8 = undefined;
    var len: usize = 0;
    try std.testing.expectEqual(Err.ok, console.read(&buf, buf.len, &len));
    try std.testing.expectEqual(@as(usize, 2), len);
    try std.testing.expectEqualSlices(u8, "ab", buf[0..len]);
}

test "read is bounded by cap even with more bytes waiting" {
    var console = freshConsole();
    try std.testing.expectEqual(Err.ok, console.init(115200));
    fake.state.rx = "abcdef";
    var buf: [3]u8 = undefined;
    var len: usize = 0;
    try std.testing.expectEqual(Err.ok, console.read(&buf, buf.len, &len));
    try std.testing.expectEqual(@as(usize, 3), len);
    try std.testing.expectEqualSlices(u8, "abc", buf[0..len]);
}

test "console wiring pins the provisional SCI8 channel and pins" {
    try std.testing.expectEqual(@as(u8, 8), Wiring.sci_channel);
    try std.testing.expectEqual(Pin.pack(13, 2), Wiring.pin_txd);
    try std.testing.expectEqual(Pin.pack(13, 3), Wiring.pin_rxd);
    try std.testing.expectEqual(Pin.pack(13, 4), Wiring.pin_rts);
    try std.testing.expectEqual(Pin.pack(13, 5), Wiring.pin_cts);
    try std.testing.expectEqual(@as(u32, 16_000_000), Wiring.min_pclka_hz);
    try std.testing.expectEqual(@as(u8, 0x04), Wiring.psel_sci_async);
    try std.testing.expectEqual(@as(u8, 3), Wiring.clock_id_pclka);
}
