//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The part of the `fw_rtos` (`_tx_queue_*` ABI) a queue binding needs: three entry points and the
//! handful of values they speak in.
//!
//! The entry points are a comptime value rather than `extern` names, so a
//! host test hands in fakes and only an ARM image binds the kernel. The
//! status numbers match the `_tx_queue_*` ABI values.

/// `_tx_*` `UINT` and `ULONG`, as the C ABI of the target spells them.
pub const Uint = u32;
pub const Ulong = usize;

/// An opaque `TX_QUEUE *` handle; control-block layout belongs to `fw_rtos`.
pub const Handle = *anyopaque;

pub const Api = struct {
    /// `tx_queue_send`.
    send: *const fn (queue: Handle, source: *anyopaque, wait: Ulong) Uint,
    /// `tx_queue_receive`.
    receive: *const fn (queue: Handle, destination: *anyopaque, wait: Ulong) Uint,
    /// `tx_queue_info_get`. Every output but `enqueued` and
    /// `available_storage` is passed as null.
    info_get: *const fn (
        queue: Handle,
        name: ?*?[*:0]u8,
        enqueued: ?*Ulong,
        available_storage: ?*Ulong,
        first_suspended: ?*?*anyopaque,
        suspended_count: ?*Ulong,
        next_queue: ?*?*anyopaque,
    ) Uint,
};

/// The return values this binding tells apart. Every other one is a failure.
pub const Status = struct {
    pub const success: Uint = 0x00;
    pub const queue_empty: Uint = 0x0A;
    pub const queue_full: Uint = 0x0B;
    pub const failure: Uint = 0xFF;
};

/// Signed `i32` return codes spoken by `fw_rtos` queue adapters and `SVC #2`.
pub const ReturnCode = struct {
    pub const ok: i32 = 0;
    pub const queue_empty: i32 = @intCast(Status.queue_empty);
    pub const queue_full: i32 = @intCast(Status.queue_full);
    pub const failed: i32 = -1;
};

/// Typed error set for `fw_rtos` queue adapter and `SVC #2` results.
pub const QueueStatusError = error{
    QueueEmpty,
    QueueFull,
    Failed,
};

/// Decode a signed `fw_rtos` queue return code into a typed Zig error union.
pub fn decodeReturnCode(rc: i32) QueueStatusError!void {
    return switch (rc) {
        ReturnCode.ok => {},
        ReturnCode.queue_empty => error.QueueEmpty,
        ReturnCode.queue_full => error.QueueFull,
        else => error.Failed,
    };
}

/// Map a `QueueStatusError` back to the `_tx_queue_*` wire `Status` value.
pub fn statusFromError(err: QueueStatusError) Uint {
    return switch (err) {
        error.QueueEmpty => Status.queue_empty,
        error.QueueFull => Status.queue_full,
        error.Failed => Status.failure,
    };
}

/// Translate a signed `fw_rtos` return code to the `_tx_queue_*` wire `Status`.
pub fn statusFromReturnCode(rc: i32) Uint {
    decodeReturnCode(rc) catch |err| return statusFromError(err);
    return Status.success;
}

pub const Wait = struct {
    /// `TX_NO_WAIT`: return at once instead of suspending the caller.
    pub const none: Ulong = 0;
};

/// An `fw_rtos` queue message is one to sixteen 32-bit words.
pub const Message = struct {
    pub const word_bytes = 4;
    pub const min_words = 1;
    pub const max_words = 16;
    pub const max_bytes = max_words * word_bytes;
};
