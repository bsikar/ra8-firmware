//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const common = @import("net_types").ether_common;

pub const max_frame = common.max_frame;
pub const min_frame = common.min_frame;
pub const mac_len = common.mac_len;
pub const hdr_bytes = common.hdr_bytes;
pub const etype_off = common.etype_off;
pub const rx_align = common.rx_align;
pub const ethertype_ipv4 = common.ethertype_ipv4;
pub const ethertype_arp = common.ethertype_arp;
pub const ethertype_rarp = common.ethertype_rarp;
pub const unpackMac = common.unpackMac;
pub const stampMac = common.stampMac;
pub const ethertypeForCmd = common.ethertypeForCmd;
pub const writeEthHeader = common.writeEthHeader;
pub const packetToBuffer = common.packetToBuffer;
pub const padRunt = common.padRunt;
pub const setPacketInterface = common.setPacketInterface;
pub const packetRelease = common.packetRelease;
pub const packetTransmitRelease = common.packetTransmitRelease;
pub const dispatchToNetx = common.dispatchToNetx;
pub const txThreadCreate = common.txThreadCreate;
pub const setLinkState = common.setLinkState;
