//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding zero-allocation ESP-Hosted SPI transport state machine:
//!   - Monotonic TX sequence numbering and RPC UID allocation
//!   - Flow-control throttle tracking (`H_FLOW_CTRL_ON` / `OFF`)
//!   - RX frame classification, fragment reassembly, and interface demux
//!     (`serial` RPC, `sta`/`ap` Ethernet, `hci`, `priv` boot-init)
//!   - Synchronous pending-RPC UID correlation matcher

const spi = @import("spi_frame.zig");
const schema = @import("schema.zig");
const rpc = @import("codec_rpc.zig");

/// Cumulative transport diagnostic counters.
pub const Stats = struct {
    tx_frames: u32 = 0,
    tx_rpc: u32 = 0,
    tx_eth: u32 = 0,
    tx_hci: u32 = 0,
    rx_idle: u32 = 0,
    rx_malformed: u32 = 0,
    rx_bad_checksum: u32 = 0,
    rx_rpc: u32 = 0,
    rx_rpc_decode_err: u32 = 0,
    rx_eth: u32 = 0,
    rx_hci: u32 = 0,
    rx_priv_init: u32 = 0,
    rx_unrouted: u32 = 0,
    rx_frag_errors: u32 = 0,
    throttle_on_events: u32 = 0,
    throttle_off_events: u32 = 0,
};

/// Tracks one in-flight synchronous RPC request awaiting its matching response.
pub const PendingRpc = struct {
    armed: bool = false,
    uid: u32 = 0,
    expected_resp_id: schema.RpcId = .invalid,

    pub fn arm(self: *PendingRpc, uid: u32, req_id: schema.RpcId) bool {
        const resp_id = schema.respIdForReq(req_id) orelse return false;
        self.armed = true;
        self.uid = uid;
        self.expected_resp_id = resp_id;
        return true;
    }

    pub fn disarm(self: *PendingRpc) void {
        self.armed = false;
        self.uid = 0;
        self.expected_resp_id = .invalid;
    }

    pub fn matches(self: *const PendingRpc, msg: *const schema.RpcMessage) bool {
        if (!self.armed) return false;
        if (msg.msg_type != .resp) return false;
        return msg.uid == self.uid and msg.msg_id == self.expected_resp_id;
    }
};

/// Result of feeding one received SPI transaction buffer into `Transport`.
pub const RxEvent = union(enum) {
    idle,
    malformed,
    bad_checksum,
    fragment_pending,
    fragment_error,
    priv_init: struct {
        caps: spi.PrivInit.DecodedCaps,
        had_ra8fw276_quirk: bool,
    },
    rpc: struct {
        endpoint: spi.SerialTlv.Endpoint,
        message: schema.RpcMessage,
        matched_pending: bool,
    },
    rpc_decode_error,
    ethernet: struct {
        if_type: spi.IfType,
        if_num: u4,
        data: []const u8,
    },
    hci: struct {
        pkt_type: u8,
        data: []const u8,
    },
    unrouted: struct {
        if_type: spi.IfType,
        if_num: u4,
        len: u16,
    },
};

/// Zero-allocation ESP-Hosted SPI transport controller.
pub const Transport = struct {
    tx_seq: u16 = 0,
    next_uid: u32 = 1,
    wifi_tx_throttled: bool = false,
    pending: PendingRpc = .{},
    reassembler: spi.Reassembler = .{},
    stats: Stats = .{},

    pub fn init() Transport {
        return .{};
    }

    pub fn initInPlace(self: *Transport) void {
        self.* = .{};
    }

    pub fn allocateUid(self: *Transport) u32 {
        const uid = self.next_uid;
        self.next_uid +%= 1;
        if (self.next_uid == 0) self.next_uid = 1;
        return uid;
    }

    fn nextSeq(self: *Transport) u16 {
        const s = self.tx_seq;
        self.tx_seq +%= 1;
        return s;
    }

    /// Populate `tx_buf` with an idle filler transaction.
    pub fn prepareFillerTx(_: *Transport, tx_buf: []u8) void {
        spi.writeFiller(tx_buf);
    }

    /// Populate `tx_buf` with the 17-byte `ESP_PRIV_EVENT_INIT` capability frame.
    pub fn prepareCapsInitTx(self: *Transport, tx_buf: []u8, caps: spi.PrivInit.Capabilities) ?usize {
        var raw: [spi.PrivInit.encoded_len]u8 = undefined;
        const encoded = spi.PrivInit.encodeCapabilities(&raw, caps) orelse return null;
        if (!spi.packFrame(tx_buf, .{
            .if_type = .priv,
            .if_num = 0,
            .seq_num = self.nextSeq(),
            .pkt_type = spi.PrivInit.pkt_type_event,
        }, encoded)) {
            return null;
        }
        self.stats.tx_frames +|= 1;
        return @as(usize, spi.Frame.header_bytes) + encoded.len;
    }

    /// Encode an `RpcMessage` into `tx_buf` as a sealed SPI serial frame.
    /// If `arm_pending` is true and `msg.msg_type == .req`, arms the synchronous
    /// `PendingRpc` matcher for the corresponding `Resp_*` ID and UID.
    pub fn prepareRpcTx(
        self: *Transport,
        tx_buf: []u8,
        msg: *const schema.RpcMessage,
        arm_pending: bool,
    ) rpc.FrameRpcError!usize {
        const seq = self.nextSeq();
        const span = try rpc.encodeRpcSpiFrame(msg, tx_buf, seq, spi.Flags.none);
        if (arm_pending and msg.msg_type == .req) {
            _ = self.pending.arm(msg.uid, msg.msg_id);
        }
        self.stats.tx_frames +|= 1;
        self.stats.tx_rpc +|= 1;
        return span;
    }

    /// Frame an outbound STA/AP Ethernet packet into `tx_buf`.
    /// Returns `null` if throttled (when `respect_throttle` is true) or oversized.
    pub fn prepareEthTx(
        self: *Transport,
        tx_buf: []u8,
        if_type: spi.IfType,
        if_num: u4,
        eth_frame: []const u8,
        respect_throttle: bool,
    ) ?usize {
        if (respect_throttle and self.wifi_tx_throttled) return null;
        if (if_type != .sta and if_type != .ap) return null;
        if (!spi.packFrame(tx_buf, .{
            .if_type = if_type,
            .if_num = if_num,
            .seq_num = self.nextSeq(),
        }, eth_frame)) {
            return null;
        }
        self.stats.tx_frames +|= 1;
        self.stats.tx_eth +|= 1;
        return @as(usize, spi.Frame.header_bytes) + eth_frame.len;
    }

    /// Frame an outbound BLE HCI H4 packet into `tx_buf` (`hci_pkt_type` in header byte 11).
    pub fn prepareHciTx(
        self: *Transport,
        tx_buf: []u8,
        hci_pkt_type: u8,
        hci_payload: []const u8,
    ) ?usize {
        if (!spi.packFrame(tx_buf, .{
            .if_type = .hci,
            .if_num = 0,
            .seq_num = self.nextSeq(),
            .pkt_type = hci_pkt_type,
        }, hci_payload)) {
            return null;
        }
        self.stats.tx_frames +|= 1;
        self.stats.tx_hci +|= 1;
        return @as(usize, spi.Frame.header_bytes) + hci_payload.len;
    }

    /// Process one received SPI transaction buffer: updates flow-control state,
    /// handles fragmentation reassembly, routes by interface, and decodes RPCs.
    pub fn processRxFrame(self: *Transport, rx_buf: []const u8) RxEvent {
        const classified = spi.classify(rx_buf);
        const view: spi.View, const had_quirk: bool = switch (classified) {
            .idle => {
                self.stats.rx_idle +|= 1;
                return .idle;
            },
            .malformed => {
                self.stats.rx_malformed +|= 1;
                return .malformed;
            },
            .bad_checksum => {
                self.stats.rx_bad_checksum +|= 1;
                return .bad_checksum;
            },
            .data => |v| .{ v, false },
            .priv_init => |v| .{ v, true },
        };

        switch (view.header.throttle_cmd) {
            .on => {
                self.wifi_tx_throttled = true;
                self.stats.throttle_on_events +|= 1;
            },
            .off => {
                self.wifi_tx_throttled = false;
                self.stats.throttle_off_events +|= 1;
            },
            .none, .reserved => {},
        }

        const use_reasm = view.moreFragment() or
            (self.reassembler.active and view.header.if_type == self.reassembler.if_type and view.header.if_num == self.reassembler.if_num);
        const payload: []const u8 = if (use_reasm) blk: {
            switch (self.reassembler.feed(view, rx_buf)) {
                .pending => return .fragment_pending,
                .overflow_or_mismatch => {
                    self.stats.rx_frag_errors +|= 1;
                    return .fragment_error;
                },
                .complete => |full| break :blk full,
            }
        } else view.payload(rx_buf);

        return switch (view.header.if_type) {
            .serial => self.handleSerial(payload),
            .sta, .ap => blk: {
                self.stats.rx_eth +|= 1;
                break :blk .{ .ethernet = .{
                    .if_type = view.header.if_type,
                    .if_num = view.header.if_num,
                    .data = payload,
                } };
            },
            .hci => blk: {
                self.stats.rx_hci +|= 1;
                break :blk .{ .hci = .{
                    .pkt_type = view.header.pkt_type,
                    .data = payload,
                } };
            },
            .priv => blk: {
                if (spi.PrivInit.decodeCapabilities(payload)) |caps| {
                    self.stats.rx_priv_init +|= 1;
                    break :blk .{ .priv_init = .{
                        .caps = caps,
                        .had_ra8fw276_quirk = had_quirk,
                    } };
                }
                self.stats.rx_unrouted +|= 1;
                break :blk .{ .unrouted = .{
                    .if_type = view.header.if_type,
                    .if_num = view.header.if_num,
                    .len = view.len,
                } };
            },
            else => blk: {
                self.stats.rx_unrouted +|= 1;
                break :blk .{ .unrouted = .{
                    .if_type = view.header.if_type,
                    .if_num = view.header.if_num,
                    .len = view.len,
                } };
            },
        };
    }

    fn handleSerial(self: *Transport, payload: []const u8) RxEvent {
        const tlv = spi.SerialTlv.decode(payload) orelse {
            self.stats.rx_rpc_decode_err +|= 1;
            return .rpc_decode_error;
        };
        const msg = rpc.decodeRpc(tlv.body) catch {
            self.stats.rx_rpc_decode_err +|= 1;
            return .rpc_decode_error;
        };
        const matched = (tlv.endpoint == .rsp) and self.pending.matches(&msg);
        if (matched) self.pending.disarm();
        self.stats.rx_rpc +|= 1;
        return .{ .rpc = .{
            .endpoint = tlv.endpoint,
            .message = msg,
            .matched_pending = matched,
        } };
    }
};
