//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public API root for `fw_audio` pure-Zig freestanding lossless decoders:
//! - FLAC metadata, SEEKTABLE, Vorbis comments, embedded PICTURE (RA8FW-1666)
//! - FLAC fixed/LPC/Rice decoder & stereo decorrelation (RA8FW-1667)
//! - FLAC CRC-8/CRC-16 & streaming MD5 verification (RA8FW-1668)
//! - WAV/RIFF, RF64, and AIFF/AIFC streaming decoder with seek (RA8FW-1669)
//! - ALAC magic-cookie & adaptive Golomb-Rice/LMS decoder (RA8FW-1670)
//! - DSF & DFF/DSDIFF DSD container parsers with ID3v2/channel map (RA8FW-1671)
//! - DSD64/128/256-to-PCM multi-stage half-band FIR decimator (RA8FW-1672)
//! - Cortex-M85 Helium MVE `@Vector` kernels with bit-exact scalar parity (RA8FW-1674)

const std = @import("std");

pub const common = @import("common.zig");
pub const mve_kernels = @import("mve_kernels.zig");
pub const flac_meta = @import("flac_meta.zig");
pub const flac_crc = @import("flac_crc.zig");
pub const flac_decoder = @import("flac_decoder.zig");
pub const wav_aiff = @import("wav_aiff.zig");
pub const alac = @import("alac.zig");
pub const dsd_container = @import("dsd_container.zig");
pub const dsd_decimator = @import("dsd_decimator.zig");

pub const LosslessError = common.LosslessError;
pub const KernelMode = common.KernelMode;
pub const BitOrder = common.BitOrder;
pub const ChannelRole = common.ChannelRole;
pub const SeekPoint = common.SeekPoint;

pub const FlacStreamInfo = flac_meta.StreamInfo;
pub const FlacMetadata = flac_meta.MetadataSummary;
pub const FlacDecoder = flac_decoder.FlacDecoder;
pub const StereoFlacDecoder = flac_decoder.StereoFlacDecoder;
pub const StandardFlacDecoder = flac_decoder.StandardFlacDecoder;

pub const WavAiffInfo = wav_aiff.StreamInfo;
pub const WavAiffDecoder = wav_aiff.WavAiffDecoder;

pub const AlacConfig = alac.SpecificConfig;
pub const AlacDecoder = alac.AlacDecoder;
pub const StereoAlacDecoder = alac.StereoAlacDecoder;
pub const StandardAlacDecoder = alac.StandardAlacDecoder;

pub const DsdRate = dsd_container.DsdRate;
pub const DsdInfo = dsd_container.DsdInfo;
pub const DsdReader = dsd_container.DsdReader;
pub const DecimationFactor = dsd_decimator.DecimationFactor;
pub const DsdDecimator = dsd_decimator.DsdDecimator;
pub const StereoDsdDecimator = dsd_decimator.StereoDsdDecimator;
pub const MultiChannelDsdDecimator = dsd_decimator.MultiChannelDsdDecimator;

// --- tests ---

test {
    std.testing.refAllDecls(@This());
}
