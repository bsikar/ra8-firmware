//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The bounded XML emitter: pure string construction over caller-owned
//! storage. No allocation, no recursion, no global state.
//!
//! Every append is length-checked before a byte is written, so a refused call
//! leaves the document exactly as the last accepted call left it. Failure is
//! sticky: the first refusal is remembered and every later call is a no-op
//! returning it, which is what lets a caller test once at `finish` instead of
//! after each append.

const std = @import("std");

const entity = @import("entity.zig");
const name = @import("name.zig");

/// Why an append was refused. Mapped to `ra8_err_t` at the membrane.
pub const Error = error{
    /// The document or the frame stack is full.
    NoSpace,
    /// A name, a value or a pointer the caller supplied is unusable.
    InvalidArgument,
    /// The call is not legal where the document currently stands.
    InvalidState,
};

/// One open element. The name is copied, not borrowed, so a document may be
/// built from names assembled in a scratch buffer that is overwritten between
/// calls.
pub const Frame = extern struct {
    name: [name.limits.name_cap]u8,

    /// The stored name as a slice, terminator excluded.
    pub fn text(self: *const Frame) []const u8 {
        return self.name[0..std.mem.indexOfScalar(u8, &self.name, 0).?];
    }
};

/// The one declaration every document in this tree carries.
const declaration_text = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>";

/// Builder state over a caller-owned buffer and element stack.
pub const Writer = struct {
    out: []u8,
    frames: []Frame,
    len: usize = 0,
    depth: usize = 0,
    status: ?Error = null,
    tag_open: bool = false,

    /// Bind a writer to caller storage and clear it to an empty document.
    pub fn init(out: []u8, frames: []Frame) Error!Writer {
        if (out.len == 0 or frames.len == 0) return Error.InvalidArgument;
        out[0] = 0;
        return .{ .out = out, .frames = frames };
    }

    /// Emit the XML declaration. Legal only as the document's first bytes.
    pub fn declaration(self: *Writer) Error!void {
        try self.usable();
        if (self.depth != 0 or self.len != 0) return self.fail(Error.InvalidState);
        try self.put(declaration_text);
    }

    /// Open an element, leaving its start tag ready to take attributes.
    pub fn startElement(self: *Writer, tag: []const u8) Error!void {
        try self.usable();
        if (!name.isValid(tag)) return self.fail(Error.InvalidArgument);
        if (tag.len > name.limits.name_bytes) return self.fail(Error.NoSpace);
        if (self.depth >= self.frames.len) return self.fail(Error.NoSpace);

        try self.closeTag();
        try self.put("<");
        try self.put(tag);

        const frame = &self.frames[self.depth];
        @memcpy(frame.name[0..tag.len], tag);
        frame.name[tag.len] = 0;
        self.depth += 1;
        self.tag_open = true;
    }

    /// Add an attribute to the start tag still being written.
    pub fn attr(self: *Writer, key: []const u8, value: []const u8) Error!void {
        try self.usable();
        if (!name.isValid(key)) return self.fail(Error.InvalidArgument);
        if (!self.tag_open) return self.fail(Error.InvalidState);

        try self.put(" ");
        try self.put(key);
        try self.put("=\"");
        try self.putEscaped(value);
        try self.put("\"");
    }

    /// Append escaped character data inside the open element.
    pub fn text(self: *Writer, content: []const u8) Error!void {
        try self.usable();
        if (self.depth == 0) return self.fail(Error.InvalidState);
        try self.closeTag();
        try self.putEscaped(content);
    }

    /// Close the innermost open element, as `<name/>` when it stayed empty.
    pub fn endElement(self: *Writer) Error!void {
        try self.usable();
        if (self.depth == 0) return self.fail(Error.InvalidState);

        if (self.tag_open) {
            try self.put("/>");
            self.tag_open = false;
            self.depth -= 1;
            return;
        }
        try self.put("</");
        try self.put(self.frames[self.depth - 1].text());
        try self.put(">");
        self.depth -= 1;
    }

    /// Settle the document and hand back its length.
    pub fn finish(self: *Writer) Error!usize {
        if (self.status) |err| return err;
        if (self.depth != 0 or self.tag_open) return self.fail(Error.InvalidState);
        return self.len;
    }

    /// The document written so far, terminator excluded.
    pub fn written(self: *const Writer) []const u8 {
        return self.out[0..self.len];
    }

    /// Refuse unless the builder is armed and has not yet refused anything.
    fn usable(self: *Writer) Error!void {
        if (self.status) |err| return err;
    }

    /// Record the first refusal and hand it back unchanged.
    fn fail(self: *Writer, err: Error) Error {
        if (self.status == null) self.status = err;
        return err;
    }

    /// Append `bytes`, or refuse without touching the document.
    fn put(self: *Writer, bytes: []const u8) Error!void {
        // One byte is always held back for the terminator the C ABI promises.
        if (self.len + bytes.len + 1 > self.out.len) return self.fail(Error.NoSpace);
        @memcpy(self.out[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
        self.out[self.len] = 0;
    }

    /// Append `bytes` with the five predefined entities substituted.
    ///
    /// Byte at a time rather than measure-then-copy, so a value that overruns
    /// leaves the prefix that fitted exactly as the C did.
    fn putEscaped(self: *Writer, bytes: []const u8) Error!void {
        for (bytes) |byte| {
            if (entity.form(byte)) |ent| {
                try self.put(ent);
            } else {
                try self.put(&[_]u8{byte});
            }
        }
    }

    /// Close a pending start tag with `>` so content may follow.
    fn closeTag(self: *Writer) Error!void {
        if (!self.tag_open) return;
        try self.put(">");
        self.tag_open = false;
    }
};

// --- tests ---

const writer = @This();

const Harness = struct {
    buffer: [512]u8 = undefined,
    frames: [8]writer.Frame = undefined,

    fn open(self: *Harness) writer.Writer {
        return writer.Writer.init(&self.buffer, &self.frames) catch unreachable;
    }
};

test "init refuses empty storage" {
    var buffer: [8]u8 = undefined;
    var frames: [2]writer.Frame = undefined;
    try std.testing.expectError(writer.Error.InvalidArgument, writer.Writer.init(buffer[0..0], &frames));
    try std.testing.expectError(writer.Error.InvalidArgument, writer.Writer.init(&buffer, frames[0..0]));
}

test "a document of declaration, attributes and text" {
    var harness = Harness{};
    var w = harness.open();

    try w.declaration();
    try w.startElement("package");
    try w.attr("version", "3.0");
    try w.startElement("title");
    try w.text("Fire & Ice");
    try w.endElement();
    try w.endElement();

    const length = try w.finish();
    try std.testing.expectEqualStrings(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
            "<package version=\"3.0\"><title>Fire &amp; Ice</title></package>",
        w.written(),
    );
    try std.testing.expectEqual(w.written().len, length);
}

test "an element that took nothing closes as an empty element" {
    var harness = Harness{};
    var w = harness.open();

    try w.startElement("meta");
    try w.attr("name", "cover");
    try w.endElement();

    _ = try w.finish();
    try std.testing.expectEqualStrings("<meta name=\"cover\"/>", w.written());
}

test "attribute values escape all five, not just the three text needs" {
    var harness = Harness{};
    var w = harness.open();

    try w.startElement("a");
    try w.attr("v", "<&>\"'");
    try w.endElement();

    _ = try w.finish();
    try std.testing.expectEqualStrings("<a v=\"&lt;&amp;&gt;&quot;&apos;\"/>", w.written());
}

test "the declaration is legal only as the first bytes" {
    var harness = Harness{};
    var w = harness.open();

    try w.startElement("root");
    try std.testing.expectError(writer.Error.InvalidState, w.declaration());
}

test "failure is sticky and every later call repeats it" {
    var harness = Harness{};
    var w = harness.open();

    try std.testing.expectError(writer.Error.InvalidArgument, w.startElement("1bad"));
    try std.testing.expectError(writer.Error.InvalidArgument, w.startElement("good"));
    try std.testing.expectError(writer.Error.InvalidArgument, w.text("anything"));
    try std.testing.expectError(writer.Error.InvalidArgument, w.finish());
}

test "text outside any element is refused" {
    var harness = Harness{};
    var w = harness.open();
    try std.testing.expectError(writer.Error.InvalidState, w.text("loose"));
}

test "an attribute after content is refused" {
    var harness = Harness{};
    var w = harness.open();

    try w.startElement("a");
    try w.text("content");
    try std.testing.expectError(writer.Error.InvalidState, w.attr("late", "1"));
}

test "closing more elements than were opened is refused" {
    var harness = Harness{};
    var w = harness.open();

    try w.startElement("a");
    try w.endElement();
    try std.testing.expectError(writer.Error.InvalidState, w.endElement());
}

test "finishing with an element still open is refused" {
    var harness = Harness{};
    var w = harness.open();

    try w.startElement("a");
    try w.text("x");
    try std.testing.expectError(writer.Error.InvalidState, w.finish());
}

test "the frame stack bounds nesting depth" {
    var buffer: [128]u8 = undefined;
    var frames: [2]writer.Frame = undefined;
    var w = try writer.Writer.init(&buffer, &frames);

    try w.startElement("a");
    try w.startElement("b");
    try std.testing.expectError(writer.Error.NoSpace, w.startElement("c"));
}

test "a name longer than a frame holds is refused" {
    var harness = Harness{};
    var w = harness.open();

    const long = &@as([64:0]u8, @splat('a'));
    try std.testing.expectError(writer.Error.NoSpace, w.startElement(long));
}

test "a name that exactly fills a frame is accepted and closed by name" {
    var harness = Harness{};
    var w = harness.open();

    const exact = &@as([63:0]u8, @splat('a'));
    try w.startElement(exact);
    try w.text("x");
    try w.endElement();

    _ = try w.finish();
    try std.testing.expectEqualStrings("<" ++ exact ++ ">x</" ++ exact ++ ">", w.written());
}

test "a document that overruns its buffer refuses and stays refused" {
    var buffer: [16]u8 = undefined;
    var frames: [4]writer.Frame = undefined;
    var w = try writer.Writer.init(&buffer, &frames);

    try std.testing.expectError(writer.Error.NoSpace, w.declaration());
    try std.testing.expectError(writer.Error.NoSpace, w.startElement("a"));
}

test "names are copied, so a reused scratch buffer is safe" {
    var harness = Harness{};
    var w = harness.open();

    var scratch: [8]u8 = undefined;
    @memcpy(scratch[0..5], "outer");
    try w.startElement(scratch[0..5]);
    @memcpy(scratch[0..5], "XXXXX");

    try w.endElement();
    _ = try w.finish();
    try std.testing.expectEqualStrings("<outer/>", w.written());
}

test "the buffer holds a terminator after every accepted append" {
    var harness = Harness{};
    var w = harness.open();

    try w.startElement("a");
    try std.testing.expectEqual(@as(u8, 0), harness.buffer[w.len]);
    try w.endElement();
    try std.testing.expectEqual(@as(u8, 0), harness.buffer[w.len]);
}
