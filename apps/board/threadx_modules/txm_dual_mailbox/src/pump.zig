//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Moves ZMOD IpcQueuePool messages through the mailbox block's slots
//! (`RA8FW-1621`).

const shared = @import("shared.zig");

const Message = [shared.message_words]u32;

fn barrier() void {
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn qidOf(queue: *anyopaque) u32 {
    const raw = @intFromPtr(queue);
    return @intCast(raw - 1);
}

/// Move one message from `queue` into `slot`, once the other core has taken the last one.
pub fn send(pool: anytype, queue: *anyopaque, slot: *volatile shared.Slot) bool {
    if (slot.ack != slot.seq) return false;
    var message: Message = undefined;
    const bytes: [*]u8 = @ptrCast(&message);
    if (pool.receive(qidOf(queue), bytes, @sizeOf(Message)) != 0) return false;
    for (&message, 0..) |*word, i| slot.words[i] = word.*;
    barrier();
    slot.seq +%= 1;
    barrier();
    return true;
}

/// Move the message waiting in `slot` into `queue` and ack it.
pub fn take(pool: anytype, slot: *volatile shared.Slot, queue: *anyopaque) bool {
    const seq = slot.seq;
    if (slot.ack == seq) return false;
    barrier();
    var message: Message = undefined;
    for (&message, 0..) |*word, i| word.* = slot.words[i];
    const bytes: [*]const u8 = @ptrCast(&message);
    if (pool.send(qidOf(queue), bytes, @sizeOf(Message)) != 0) return false;
    slot.ack = seq;
    barrier();
    return true;
}

/// Take the message waiting in `slot`, if there is one, and drop it.
pub fn discard(slot: *volatile shared.Slot) bool {
    const seq = slot.seq;
    if (slot.ack == seq) return false;
    slot.ack = seq;
    barrier();
    return true;
}
