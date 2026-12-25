//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-allocation `.tflite` (schema v3 / "TFL3") model reader built over
//! `flatbuffer.zig`. VTable offsets and enum codes match TensorFlow Lite
//! `schema_generated.h` (schema version 3).

const std = @import("std");
const fb = @import("flatbuffer.zig");

pub const file_identifier: *const [4]u8 = "TFL3";
pub const expected_schema_version: u32 = 3;
pub const ethos_u_custom_code: []const u8 = "ethos-u";

pub const Error = fb.Error || error{
    UnsupportedSchemaVersion,
    InvalidTensorType,
    InvalidShape,
    InvalidIndex,
    InvalidBuiltinOptions,
    ArithmeticOverflow,
};

pub const TensorType = enum(i8) {
    float32 = 0,
    float16 = 1,
    int32 = 2,
    uint8 = 3,
    int64 = 4,
    string = 5,
    boolean = 6,
    int16 = 7,
    complex64 = 8,
    int8 = 9,
    float64 = 10,
    complex128 = 11,
    uint64 = 12,
    resource = 13,
    variant = 14,
    uint32 = 15,
    uint16 = 16,
    int4 = 17,
    bfloat16 = 18,
    int2 = 19,
    uint4 = 20,
    float8_e4m3fn = 21,
    float8_e5m2 = 22,
    _,

    pub fn elementBytes(self: TensorType) ?usize {
        return switch (self) {
            .float32, .int32, .uint32 => 4,
            .float16, .int16, .uint16, .bfloat16 => 2,
            .uint8, .int8, .boolean, .float8_e4m3fn, .float8_e5m2 => 1,
            .int64, .uint64, .float64, .complex64 => 8,
            .complex128 => 16,
            else => null,
        };
    }
};

pub const Padding = enum(i8) {
    same = 0,
    valid = 1,
    _,
};

pub const Activation = enum(i8) {
    none = 0,
    relu = 1,
    relu_n1_to_1 = 2,
    relu6 = 3,
    tanh = 4,
    sign_bit = 5,
    _,
};

pub const BuiltinOperator = enum(i32) {
    add = 0,
    average_pool_2d = 1,
    concatenation = 2,
    conv_2d = 3,
    depthwise_conv_2d = 4,
    dequantize = 6,
    fully_connected = 9,
    logistic = 14,
    max_pool_2d = 17,
    mul = 18,
    relu = 19,
    relu_n1_to_1 = 20,
    relu6 = 21,
    reshape = 22,
    softmax = 25,
    custom = 32,
    pad = 34,
    mean = 40,
    sub = 41,
    quantize = 114,
    _,
};

pub const BuiltinOptionsType = enum(u8) {
    none = 0,
    conv_2d = 1,
    depthwise_conv_2d = 2,
    pool_2d = 5,
    fully_connected = 8,
    softmax = 9,
    add = 11,
    reshape = 17,
    mul = 21,
    _,
};

// VTable offsets from TensorFlow Lite schema_generated.h.
const vt_model_version: u16 = 4;
const vt_model_operator_codes: u16 = 6;
const vt_model_subgraphs: u16 = 8;
const vt_model_description: u16 = 10;
const vt_model_buffers: u16 = 12;
const vt_model_metadata: u16 = 16;

const vt_opcode_deprecated_builtin: u16 = 4;
const vt_opcode_custom_code: u16 = 6;
const vt_opcode_version: u16 = 8;
const vt_opcode_builtin: u16 = 10;

const vt_subgraph_tensors: u16 = 4;
const vt_subgraph_inputs: u16 = 6;
const vt_subgraph_outputs: u16 = 8;
const vt_subgraph_operators: u16 = 10;
const vt_subgraph_name: u16 = 12;

const vt_tensor_shape: u16 = 4;
const vt_tensor_type: u16 = 6;
const vt_tensor_buffer: u16 = 8;
const vt_tensor_name: u16 = 10;
const vt_tensor_quantization: u16 = 12;
const vt_tensor_is_variable: u16 = 14;

const vt_quant_scale: u16 = 8;
const vt_quant_zero_point: u16 = 10;
const vt_quant_dim: u16 = 16;

const vt_op_opcode_index: u16 = 4;
const vt_op_inputs: u16 = 6;
const vt_op_outputs: u16 = 8;
const vt_op_builtin_options_type: u16 = 10;
const vt_op_builtin_options: u16 = 12;
const vt_op_custom_options: u16 = 14;

const vt_buffer_data: u16 = 4;
const vt_metadata_name: u16 = 4;
const vt_metadata_buffer: u16 = 6;

const vt_conv_padding: u16 = 4;
const vt_conv_stride_w: u16 = 6;
const vt_conv_stride_h: u16 = 8;
const vt_conv_activation: u16 = 10;
const vt_conv_dilation_w: u16 = 12;
const vt_conv_dilation_h: u16 = 14;

const vt_dw_padding: u16 = 4;
const vt_dw_stride_w: u16 = 6;
const vt_dw_stride_h: u16 = 8;
const vt_dw_depth_mult: u16 = 10;
const vt_dw_activation: u16 = 12;
const vt_dw_dilation_w: u16 = 14;
const vt_dw_dilation_h: u16 = 16;

const vt_fc_activation: u16 = 4;
const vt_fc_weights_format: u16 = 6;
const vt_fc_keep_num_dims: u16 = 8;

const vt_reshape_new_shape: u16 = 4;
const vt_softmax_beta: u16 = 4;

const vt_pool_padding: u16 = 4;
const vt_pool_stride_w: u16 = 6;
const vt_pool_stride_h: u16 = 8;
const vt_pool_filter_w: u16 = 10;
const vt_pool_filter_h: u16 = 12;
const vt_pool_activation: u16 = 14;

const vt_add_activation: u16 = 4;
const vt_mul_activation: u16 = 4;

pub const Conv2DOptions = struct {
    padding: Padding = .same,
    stride_w: i32 = 1,
    stride_h: i32 = 1,
    activation: Activation = .none,
    dilation_w: i32 = 1,
    dilation_h: i32 = 1,
};

pub const DepthwiseConv2DOptions = struct {
    padding: Padding = .same,
    stride_w: i32 = 1,
    stride_h: i32 = 1,
    depth_multiplier: i32 = 1,
    activation: Activation = .none,
    dilation_w: i32 = 1,
    dilation_h: i32 = 1,
};

pub const FullyConnectedOptions = struct {
    activation: Activation = .none,
    weights_format: i8 = 0,
    keep_num_dims: bool = false,
};

pub const SoftmaxOptions = struct {
    beta: f32 = 1.0,
};

pub const Pool2DOptions = struct {
    padding: Padding = .same,
    stride_w: i32 = 1,
    stride_h: i32 = 1,
    filter_w: i32 = 1,
    filter_h: i32 = 1,
    activation: Activation = .none,
};

pub const Quantization = struct {
    table: fb.Table,

    pub fn scales(self: Quantization) Error!?fb.ScalarVector(f32) {
        return try self.table.readScalarVector(f32, vt_quant_scale);
    }

    pub fn zeroPoints(self: Quantization) Error!?fb.ScalarVector(i64) {
        return try self.table.readScalarVector(i64, vt_quant_zero_point);
    }

    pub fn quantizedDimension(self: Quantization) Error!i32 {
        return try self.table.readScalar(i32, vt_quant_dim, 0);
    }

    pub fn scaleForChannel(self: Quantization, channel: usize) Error!f32 {
        const vec = (try self.scales()) orelse return 1.0;
        if (vec.len() == 0) return 1.0;
        const idx = if (vec.len() == 1) 0 else channel;
        return try vec.get(idx);
    }

    pub fn zeroPointForChannel(self: Quantization, channel: usize) Error!i32 {
        const vec = (try self.zeroPoints()) orelse return 0;
        if (vec.len() == 0) return 0;
        const idx = if (vec.len() == 1) 0 else channel;
        const zp64 = try vec.get(idx);
        return std.math.cast(i32, zp64) orelse return error.ArithmeticOverflow;
    }
};

pub const Tensor = struct {
    table: fb.Table,

    pub fn shape(self: Tensor) Error!?fb.ScalarVector(i32) {
        return try self.table.readScalarVector(i32, vt_tensor_shape);
    }

    pub fn tensorType(self: Tensor) Error!TensorType {
        const raw = try self.table.readScalar(i8, vt_tensor_type, 0);
        return @fromBackingInt(@intCast(raw));
    }

    pub fn bufferIndex(self: Tensor) Error!u32 {
        return try self.table.readScalar(u32, vt_tensor_buffer, 0);
    }

    pub fn name(self: Tensor) Error![]const u8 {
        return (try self.table.readString(vt_tensor_name)) orelse "";
    }

    pub fn isVariable(self: Tensor) Error!bool {
        return try self.table.readBool(vt_tensor_is_variable, false);
    }

    pub fn quantization(self: Tensor) Error!?Quantization {
        const tbl = (try self.table.readTable(vt_tensor_quantization)) orelse return null;
        return .{ .table = tbl };
    }

    /// Compute total number of elements from `shape`, rejecting negative dims
    /// or multiplication overflow.
    pub fn elementCount(self: Tensor) Error!usize {
        const s = (try self.shape()) orelse return 0;
        if (s.len() == 0) return 1;
        var total: usize = 1;
        var i: usize = 0;
        while (i < s.len()) : (i += 1) {
            const dim = try s.get(i);
            if (dim < 0) return error.InvalidShape;
            total = std.math.mul(usize, total, @intCast(dim)) catch
                return error.ArithmeticOverflow;
        }
        return total;
    }

    /// Compute total tensor byte size (`elementCount * elementBytes`), checked.
    pub fn byteSize(self: Tensor) Error!usize {
        const ty = try self.tensorType();
        const elem = ty.elementBytes() orelse return error.InvalidTensorType;
        const count = try self.elementCount();
        return std.math.mul(usize, count, elem) catch error.ArithmeticOverflow;
    }

    /// Read a 4D NHWC shape `[n, h, w, c]`, failing if rank != 4 or any dim <= 0.
    pub fn shape4D(self: Tensor) Error![4]usize {
        const s = (try self.shape()) orelse return error.InvalidShape;
        if (s.len() != 4) return error.InvalidShape;
        var out: [4]usize = undefined;
        for (0..4) |i| {
            const d = try s.get(i);
            if (d <= 0) return error.InvalidShape;
            out[i] = @intCast(d);
        }
        return out;
    }
};

pub const OperatorCode = struct {
    table: fb.Table,

    pub fn builtinCode(self: OperatorCode) Error!BuiltinOperator {
        const dep = try self.table.readScalar(i8, vt_opcode_deprecated_builtin, 0);
        const modern = try self.table.readScalar(i32, vt_opcode_builtin, 0);
        const raw: i32 = if (modern != 0 or dep == 127) modern else @as(i32, dep);
        return @fromBackingInt(@intCast(raw));
    }

    pub fn customCode(self: OperatorCode) Error!?[]const u8 {
        return try self.table.readString(vt_opcode_custom_code);
    }

    pub fn version(self: OperatorCode) Error!i32 {
        return try self.table.readScalar(i32, vt_opcode_version, 1);
    }

    pub fn isEthosU(self: OperatorCode) Error!bool {
        if ((try self.builtinCode()) != .custom) return false;
        const code = (try self.customCode()) orelse return false;
        return std.mem.eql(u8, code, ethos_u_custom_code);
    }
};

pub const Operator = struct {
    table: fb.Table,

    pub fn opcodeIndex(self: Operator) Error!u32 {
        return try self.table.readScalar(u32, vt_op_opcode_index, 0);
    }

    pub fn inputs(self: Operator) Error!?fb.ScalarVector(i32) {
        return try self.table.readScalarVector(i32, vt_op_inputs);
    }

    pub fn outputs(self: Operator) Error!?fb.ScalarVector(i32) {
        return try self.table.readScalarVector(i32, vt_op_outputs);
    }

    pub fn builtinOptionsType(self: Operator) Error!BuiltinOptionsType {
        const raw = try self.table.readScalar(u8, vt_op_builtin_options_type, 0);
        return @fromBackingInt(@intCast(raw));
    }

    pub fn customOptions(self: Operator) Error!?[]const u8 {
        return try self.table.readByteVector(vt_op_custom_options);
    }

    fn optionsTable(self: Operator, expected: BuiltinOptionsType) Error!?fb.Table {
        const ty = try self.builtinOptionsType();
        if (ty == .none) return null;
        if (ty != expected) return error.InvalidBuiltinOptions;
        return try self.table.readTable(vt_op_builtin_options);
    }

    pub fn conv2dOptions(self: Operator) Error!Conv2DOptions {
        const t = (try self.optionsTable(.conv_2d)) orelse return .{};
        return .{
            .padding = @fromBackingInt(@intCast(try t.readScalar(i8, vt_conv_padding, 0))),
            .stride_w = try t.readScalar(i32, vt_conv_stride_w, 1),
            .stride_h = try t.readScalar(i32, vt_conv_stride_h, 1),
            .activation = @fromBackingInt(@intCast(try t.readScalar(i8, vt_conv_activation, 0))),
            .dilation_w = try t.readScalar(i32, vt_conv_dilation_w, 1),
            .dilation_h = try t.readScalar(i32, vt_conv_dilation_h, 1),
        };
    }

    pub fn depthwiseConv2dOptions(self: Operator) Error!DepthwiseConv2DOptions {
        const t = (try self.optionsTable(.depthwise_conv_2d)) orelse return .{};
        return .{
            .padding = @fromBackingInt(@intCast(try t.readScalar(i8, vt_dw_padding, 0))),
            .stride_w = try t.readScalar(i32, vt_dw_stride_w, 1),
            .stride_h = try t.readScalar(i32, vt_dw_stride_h, 1),
            .depth_multiplier = try t.readScalar(i32, vt_dw_depth_mult, 1),
            .activation = @fromBackingInt(@intCast(try t.readScalar(i8, vt_dw_activation, 0))),
            .dilation_w = try t.readScalar(i32, vt_dw_dilation_w, 1),
            .dilation_h = try t.readScalar(i32, vt_dw_dilation_h, 1),
        };
    }

    pub fn fullyConnectedOptions(self: Operator) Error!FullyConnectedOptions {
        const t = (try self.optionsTable(.fully_connected)) orelse return .{};
        return .{
            .activation = @fromBackingInt(@intCast(try t.readScalar(i8, vt_fc_activation, 0))),
            .weights_format = try t.readScalar(i8, vt_fc_weights_format, 0),
            .keep_num_dims = try t.readBool(vt_fc_keep_num_dims, false),
        };
    }

    pub fn reshapeNewShape(self: Operator) Error!?fb.ScalarVector(i32) {
        const t = (try self.optionsTable(.reshape)) orelse return null;
        return try t.readScalarVector(i32, vt_reshape_new_shape);
    }

    pub fn softmaxOptions(self: Operator) Error!SoftmaxOptions {
        const t = (try self.optionsTable(.softmax)) orelse return .{};
        return .{
            .beta = try t.readFloat32(vt_softmax_beta, 1.0),
        };
    }

    pub fn pool2dOptions(self: Operator) Error!Pool2DOptions {
        const t = (try self.optionsTable(.pool_2d)) orelse return .{};
        return .{
            .padding = @fromBackingInt(@intCast(try t.readScalar(i8, vt_pool_padding, 0))),
            .stride_w = try t.readScalar(i32, vt_pool_stride_w, 1),
            .stride_h = try t.readScalar(i32, vt_pool_stride_h, 1),
            .filter_w = try t.readScalar(i32, vt_pool_filter_w, 1),
            .filter_h = try t.readScalar(i32, vt_pool_filter_h, 1),
            .activation = @fromBackingInt(@intCast(try t.readScalar(i8, vt_pool_activation, 0))),
        };
    }

    pub fn addActivation(self: Operator) Error!Activation {
        const t = (try self.optionsTable(.add)) orelse return .none;
        return @fromBackingInt(@intCast(try t.readScalar(i8, vt_add_activation, 0)));
    }

    pub fn mulActivation(self: Operator) Error!Activation {
        const t = (try self.optionsTable(.mul)) orelse return .none;
        return @fromBackingInt(@intCast(try t.readScalar(i8, vt_mul_activation, 0)));
    }
};

pub const SubGraph = struct {
    table: fb.Table,

    pub fn name(self: SubGraph) Error![]const u8 {
        return (try self.table.readString(vt_subgraph_name)) orelse "";
    }

    pub fn tensorCount(self: SubGraph) Error!usize {
        const vec = (try self.table.readTableVector(vt_subgraph_tensors)) orelse return 0;
        return vec.len();
    }

    pub fn tensor(self: SubGraph, idx: usize) Error!Tensor {
        const vec = (try self.table.readTableVector(vt_subgraph_tensors)) orelse
            return error.InvalidIndex;
        return .{ .table = try vec.get(idx) };
    }

    pub fn inputs(self: SubGraph) Error!?fb.ScalarVector(i32) {
        return try self.table.readScalarVector(i32, vt_subgraph_inputs);
    }

    pub fn outputs(self: SubGraph) Error!?fb.ScalarVector(i32) {
        return try self.table.readScalarVector(i32, vt_subgraph_outputs);
    }

    pub fn operatorCount(self: SubGraph) Error!usize {
        const vec = (try self.table.readTableVector(vt_subgraph_operators)) orelse return 0;
        return vec.len();
    }

    pub fn operator(self: SubGraph, idx: usize) Error!Operator {
        const vec = (try self.table.readTableVector(vt_subgraph_operators)) orelse
            return error.InvalidIndex;
        return .{ .table = try vec.get(idx) };
    }
};

pub const Metadata = struct {
    table: fb.Table,

    pub fn name(self: Metadata) Error![]const u8 {
        return (try self.table.readString(vt_metadata_name)) orelse "";
    }

    pub fn bufferIndex(self: Metadata) Error!u32 {
        return try self.table.readScalar(u32, vt_metadata_buffer, 0);
    }
};

pub const Model = struct {
    root: fb.Table,

    /// Parse a `.tflite` binary buffer, checking the `"TFL3"` file identifier
    /// and schema version 3.
    pub fn parse(buf: []const u8) Error!Model {
        const reader = try fb.Reader.init(buf);
        try reader.expectIdentifier(file_identifier);
        const root = try reader.rootTable();
        const ver = try root.readScalar(u32, vt_model_version, 0);
        if (ver != expected_schema_version) {
            return error.UnsupportedSchemaVersion;
        }
        return .{ .root = root };
    }

    pub fn version(self: Model) Error!u32 {
        return try self.root.readScalar(u32, vt_model_version, 0);
    }

    pub fn description(self: Model) Error![]const u8 {
        return (try self.root.readString(vt_model_description)) orelse "";
    }

    pub fn operatorCodeCount(self: Model) Error!usize {
        const vec = (try self.root.readTableVector(vt_model_operator_codes)) orelse return 0;
        return vec.len();
    }

    pub fn operatorCode(self: Model, idx: usize) Error!OperatorCode {
        const vec = (try self.root.readTableVector(vt_model_operator_codes)) orelse
            return error.InvalidIndex;
        return .{ .table = try vec.get(idx) };
    }

    pub fn subgraphCount(self: Model) Error!usize {
        const vec = (try self.root.readTableVector(vt_model_subgraphs)) orelse return 0;
        return vec.len();
    }

    pub fn subgraph(self: Model, idx: usize) Error!SubGraph {
        const vec = (try self.root.readTableVector(vt_model_subgraphs)) orelse
            return error.InvalidIndex;
        return .{ .table = try vec.get(idx) };
    }

    pub fn bufferCount(self: Model) Error!usize {
        const vec = (try self.root.readTableVector(vt_model_buffers)) orelse return 0;
        return vec.len();
    }

    pub fn bufferData(self: Model, idx: usize) Error![]const u8 {
        const vec = (try self.root.readTableVector(vt_model_buffers)) orelse
            return error.InvalidIndex;
        const buf_tbl = try vec.get(idx);
        return (try buf_tbl.readByteVector(vt_buffer_data)) orelse &.{};
    }

    pub fn metadataCount(self: Model) Error!usize {
        const vec = (try self.root.readTableVector(vt_model_metadata)) orelse return 0;
        return vec.len();
    }

    pub fn metadata(self: Model, idx: usize) Error!Metadata {
        const vec = (try self.root.readTableVector(vt_model_metadata)) orelse
            return error.InvalidIndex;
        return .{ .table = try vec.get(idx) };
    }

    /// Look up a named metadata entry (e.g. `"OfflineMemoryAllocation"`) and
    /// return its backing buffer bytes, or `null` if absent.
    pub fn findMetadataBuffer(self: Model, target_name: []const u8) Error!?[]const u8 {
        const count = try self.metadataCount();
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const m = try self.metadata(i);
            if (std.mem.eql(u8, try m.name(), target_name)) {
                const buf_idx = try m.bufferIndex();
                return try self.bufferData(@intCast(buf_idx));
            }
        }
        return null;
    }
};
