//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap interactive USB-CDC/UART line discipline, history ring,
//! quote-aware tokenizer, and diagnostics command shell (`RA8FW-1812`).

const std = @import("std");
const services = @import("services.zig");
const commands = @import("commands.zig");

pub const max_line_len: usize = 160;
pub const max_args: usize = 12;
pub const history_depth: usize = 8;

pub const TokenizeError = error{
    TooManyArgs,
    UnterminatedQuote,
    LineTooLong,
};

pub const Config = struct {
    prompt: []const u8 = "ra8> ",
    echo: bool = true,
};

const EscState = enum(u8) {
    none = 0,
    esc = 1,
    csi = 2,
};

pub const Shell = struct {
    config: Config = .{},
    svc: services.Services,
    out: services.Output,
    line_buf: [max_line_len]u8 = @splat(0),
    line_len: usize = 0,
    last_was_cr: bool = false,
    esc_state: EscState = .none,
    history: [history_depth][max_line_len]u8 = @splat(@splat(0)),
    history_lens: [history_depth]u8 = @splat(0),
    history_head: usize = 0,
    history_count: usize = 0,
    history_cursor: ?usize = null,
    last_exit_code: u8 = 0,

    pub fn init(svc: services.Services, out: services.Output, config: Config) Shell {
        return .{
            .config = config,
            .svc = svc,
            .out = out,
        };
    }

    pub fn start(self: *Shell) void {
        self.out.writeAll(self.config.prompt);
    }

    pub fn feedSlice(self: *Shell, bytes: []const u8) usize {
        var executed: usize = 0;
        for (bytes) |b| {
            if (self.feedByte(b) != null) executed += 1;
        }
        return executed;
    }

    /// Feeds one byte from UART/USB-CDC RX. Returns command exit code if a line executed.
    pub fn feedByte(self: *Shell, b: u8) ?u8 {
        if (self.esc_state != .none) {
            self.handleEscape(b);
            return null;
        }

        if (b == 0x1B) {
            self.esc_state = .esc;
            return null;
        }

        // Ignore LF immediately following CR to avoid double execution on CRLF.
        if (b == '\n' and self.last_was_cr) {
            self.last_was_cr = false;
            return null;
        }
        self.last_was_cr = (b == '\r');

        if (b == '\r' or b == '\n') {
            if (self.config.echo) self.out.writeAll("\r\n");
            var copy: [max_line_len]u8 = undefined;
            const n = self.line_len;
            @memcpy(copy[0..n], self.line_buf[0..n]);
            self.line_len = 0;
            self.history_cursor = null;

            const trimmed = std.mem.trim(u8, copy[0..n], " \t");
            var code: u8 = commands.exit_ok;
            if (trimmed.len > 0) {
                self.pushHistory(trimmed);
                code = self.execLine(trimmed);
            }
            self.last_exit_code = code;
            self.out.writeAll(self.config.prompt);
            return code;
        }

        // Ctrl-C: abort current line.
        if (b == 0x03) {
            self.line_len = 0;
            self.history_cursor = null;
            if (self.config.echo) self.out.writeAll("^C\r\n");
            self.out.writeAll(self.config.prompt);
            return null;
        }

        // Ctrl-U: clear current line.
        if (b == 0x15) {
            self.clearCurrentLine();
            return null;
        }

        // Backspace / DEL.
        if (b == 0x08 or b == 0x7F) {
            if (self.line_len > 0) {
                self.line_len -= 1;
                if (self.config.echo) self.out.writeAll("\x08 \x08");
            }
            return null;
        }

        // Printable ASCII.
        if (b >= 0x20 and b <= 0x7E) {
            if (self.line_len < max_line_len) {
                self.line_buf[self.line_len] = b;
                self.line_len += 1;
                if (self.config.echo) self.out.writeByte(b);
            } else if (self.config.echo) {
                self.out.writeByte(0x07);
            }
        }
        return null;
    }

    pub fn execLine(self: *Shell, line: []const u8) u8 {
        var argv_buf: [max_args][]const u8 = undefined;
        var scratch: [max_line_len]u8 = undefined;
        const argc = tokenizeLine(line, &argv_buf, &scratch) catch |err| {
            self.out.print("parse error: {s}\r\n", .{@errorName(err)});
            return commands.exit_usage;
        };
        if (argc == 0) return commands.exit_ok;
        const code = commands.dispatch(argv_buf[0..argc], &self.svc, &self.out);
        self.last_exit_code = code;
        return code;
    }

    fn handleEscape(self: *Shell, b: u8) void {
        switch (self.esc_state) {
            .esc => {
                self.esc_state = if (b == '[') .csi else .none;
            },
            .csi => {
                self.esc_state = .none;
                if (b == 'A') {
                    self.recallHistoryUp();
                } else if (b == 'B') {
                    self.recallHistoryDown();
                }
            },
            .none => {},
        }
    }

    fn clearCurrentLine(self: *Shell) void {
        if (self.config.echo) {
            for (0..self.line_len) |_| self.out.writeAll("\x08 \x08");
        }
        self.line_len = 0;
    }

    fn replaceLine(self: *Shell, text: []const u8) void {
        self.clearCurrentLine();
        const n: usize = @min(text.len, max_line_len);
        @memcpy(self.line_buf[0..n], text[0..n]);
        self.line_len = n;
        if (self.config.echo) self.out.writeAll(text[0..n]);
    }

    fn pushHistory(self: *Shell, line: []const u8) void {
        const n: usize = @min(line.len, max_line_len);
        @memcpy(self.history[self.history_head][0..n], line[0..n]);
        self.history_lens[self.history_head] = @intCast(n);
        self.history_head = (self.history_head + 1) % history_depth;
        if (self.history_count < history_depth) self.history_count += 1;
    }

    fn historyEntry(self: *const Shell, steps_back: usize) []const u8 {
        const slot = (self.history_head + history_depth - 1 - steps_back) % history_depth;
        const n: usize = @min(@as(usize, self.history_lens[slot]), max_line_len);
        return self.history[slot][0..n];
    }

    fn recallHistoryUp(self: *Shell) void {
        if (self.history_count == 0) return;
        const next_idx: usize = if (self.history_cursor) |cur|
            @min(cur + 1, self.history_count - 1)
        else
            0;
        self.history_cursor = next_idx;
        self.replaceLine(self.historyEntry(next_idx));
    }

    fn recallHistoryDown(self: *Shell) void {
        const cur = self.history_cursor orelse return;
        if (cur == 0) {
            self.history_cursor = null;
            self.clearCurrentLine();
            return;
        }
        self.history_cursor = cur - 1;
        self.replaceLine(self.historyEntry(cur - 1));
    }
};

pub fn tokenizeLine(
    line: []const u8,
    out_args: [][]const u8,
    scratch: []u8,
) TokenizeError!usize {
    var argc: usize = 0;
    var spos: usize = 0;
    var i: usize = 0;

    while (i < line.len) {
        while (i < line.len and (line[i] == ' ' or line[i] == '\t')) : (i += 1) {}
        if (i >= line.len) break;
        if (argc >= out_args.len) return error.TooManyArgs;

        const tok_start = spos;
        if (line[i] == '"') {
            i += 1;
            while (i < line.len and line[i] != '"') : (i += 1) {
                if (spos >= scratch.len) return error.LineTooLong;
                scratch[spos] = line[i];
                spos += 1;
            }
            if (i >= line.len or line[i] != '"') return error.UnterminatedQuote;
            i += 1;
        } else {
            while (i < line.len and line[i] != ' ' and line[i] != '\t') : (i += 1) {
                if (spos >= scratch.len) return error.LineTooLong;
                scratch[spos] = line[i];
                spos += 1;
            }
        }
        out_args[argc] = scratch[tok_start..spos];
        argc += 1;
    }
    return argc;
}

test "tokenizeLine parses plain and double-quoted arguments with zero heap" {
    var argv: [max_args][]const u8 = undefined;
    var scratch: [max_line_len]u8 = undefined;
    const argc = try tokenizeLine("cat \"/logs/boot log.txt\" -n 64", &argv, &scratch);
    try std.testing.expectEqual(@as(usize, 4), argc);
    try std.testing.expectEqualStrings("cat", argv[0]);
    try std.testing.expectEqualStrings("/logs/boot log.txt", argv[1]);
    try std.testing.expectEqualStrings("-n", argv[2]);
    try std.testing.expectEqualStrings("64", argv[3]);

    try std.testing.expectError(error.UnterminatedQuote, tokenizeLine("cat \"unclosed", &argv, &scratch));
}

test "interactive line editing handles backspace, ctrl-c, crlf, and history" {
    var cap = services.FixedBufferOutput(1024){};
    var sh = Shell.init(.{}, cap.output(), .{ .echo = true });
    sh.start();

    // Type "helpx", backspace, Enter (CRLF) -> executes "help" once.
    const count1 = sh.feedSlice("helpx\x7F\r\n");
    try std.testing.expectEqual(@as(usize, 1), count1);
    try std.testing.expectEqual(@as(u8, 0), sh.last_exit_code);
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "Commands:") != null);

    // Ctrl-C aborts partial command without executing it.
    cap.reset();
    const count2 = sh.feedSlice("reboot\x03");
    try std.testing.expectEqual(@as(usize, 0), count2);
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "^C\r\nra8> ") != null);

    // Up arrow recalls "help" and executes it again.
    cap.reset();
    const count3 = sh.feedSlice("\x1B[A\r");
    try std.testing.expectEqual(@as(usize, 1), count3);
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "Commands:") != null);
}

test "inline diag tokenizeLine handles empty input, tabs, and arg limit overflow" {
    var args: [2][]const u8 = undefined;
    var scratch: [32]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 0), try tokenizeLine("   \t  ", &args, &scratch));
    try std.testing.expectEqual(@as(usize, 2), try tokenizeLine("ps\t-a", &args, &scratch));
    try std.testing.expectEqualStrings("ps", args[0]);
    try std.testing.expectEqualStrings("-a", args[1]);
    try std.testing.expectError(error.TooManyArgs, tokenizeLine("one two three", &args, &scratch));
}
