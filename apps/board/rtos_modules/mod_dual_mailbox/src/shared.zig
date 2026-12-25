//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The mailbox block both cores of mod_dual_mailbox agree on, in shared SRAM
//! at the address rtos_cpu1 already uses (SRAM1 upper half, unused with
//! TrustZone off). The M85 clears it before the release. CPU1 writes the status
//! words; the two slots carry queue messages each way (pump.zig).

pub const address: usize = 0x2210_0000;
/// "TXD1": CPU1's Module Manager thread is running.
pub const signature: u32 = 0x5458_4431;
/// Runs of each core's module start thread that count as a pass.
pub const pass_runs: u32 = 10;
/// Checked `add` round trips through the mailbox that count as a pass.
pub const pass_calls: u32 = 10;
/// Manager ticks the M85 runs on after CPU1's module faulted.
pub const pass_ticks: u32 = 10;
/// Where the server module is asked to store: just past this block, in
/// shared SRAM and outside every MPU region CPU1's manager gives it.
pub const poke_address: u32 = 0x2210_0100;
/// One RTOS queue message: sixteen 32-bit words (`service.message_words`).
pub const message_words = 16;

/// The CPU1 manager step that failed, if any.
pub const Step = struct {
    pub const none: u32 = 0;
    pub const initialize: u32 = 1;
    pub const object_pool: u32 = 2;
    pub const load: u32 = 3;
    pub const start: u32 = 4;
    /// The module's start thread could not be inspected.
    pub const thread: u32 = 5;
    /// CPU1's server module never attached its queues.
    pub const attach: u32 = 6;
    /// CPU1's server module reported a failure; `result` is its stage.
    pub const module: u32 = 7;
    /// Registering the memory-fault callback failed.
    pub const notify: u32 = 8;
    /// Making the queue CPU1 answers on once its module is gone failed.
    pub const queue: u32 = 9;
    /// Posting a 'module gone' fault frame failed; `result` is the error.
    pub const refuse: u32 = 10;
};

/// One direction of the mailbox: one queue message in flight at a time.
pub const Slot = extern struct {
    /// Bumped by the sending core once `words` holds a new message.
    seq: u32 = 0,
    /// Set to `seq` by the receiving core once it has taken the message.
    ack: u32 = 0,
    words: [message_words]u32 = @splat(0),
};

pub const Block = extern struct {
    signature: u32 = 0,
    /// A `Step` value; `Step.none` while every call has succeeded.
    failed_step: u32 = Step.none,
    /// The status code the failed step returned.
    result: u32 = 0,
    /// CPU1's module start thread run count, copied once per tick.
    module_runs: u32 = 0,
    /// M85 to CPU1: the module's calls.
    request: Slot = .{},
    /// CPU1 to M85: the server's answers.
    reply: Slot = .{},
    /// Calls CPU1's server module answered.
    answered: u32 = 0,
    /// Memory faults CPU1's manager reported in its module (RA8FW-842).
    cpu1_faults: u32 = 0,
};

pub fn block() *volatile Block {
    return @ptrFromInt(address);
}
