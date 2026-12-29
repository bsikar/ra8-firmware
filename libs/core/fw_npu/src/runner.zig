//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-allocation static-arena `.tflite` + Ethos-U55 Vela graph runner.
//! Parses subgraph/tensor metadata from `.tflite`, plans 16-byte-aligned
//! static SRAM tensor buffers (honoring Vela `OfflineMemoryAllocation` when
//! present), dispatches `"ethos-u"` custom ops directly to Ethos-U55 MMIO,
//! and executes remaining nodes on freestanding quantized CPU kernels.

const std = @import("std");
const mmio = @import("mmio.zig");
const ops = @import("ops.zig");
const tflite = @import("tflite.zig");
const vela = @import("npu_vela");

pub const max_tensors: usize = 64;
pub const max_channels: usize = 256;
pub const arena_align: usize = 16;

pub const Error = tflite.Error || vela.Error || mmio.Error || ops.Error || error{
    NoSubgraphs,
    TooManyTensors,
    TooManyChannels,
    ArenaTooSmall,
    UnregisteredOperator,
    UnsupportedOperator,
    NpuNotConfigured,
    InvalidTensorBinding,
    ConstantBufferTooSmall,
    PatchBufferRequired,
    TooManyRegions,
};

pub const OpMask = packed struct(u16) {
    conv_2d: bool = true,
    depthwise_conv_2d: bool = true,
    fully_connected: bool = true,
    reshape: bool = true,
    softmax: bool = true,
    add: bool = true,
    mul: bool = true,
    average_pool_2d: bool = true,
    max_pool_2d: bool = true,
    _reserved: u7 = 0,

    pub fn all() OpMask {
        return .{};
    }

    pub fn none() OpMask {
        return .{
            .conv_2d = false,
            .depthwise_conv_2d = false,
            .fully_connected = false,
            .reshape = false,
            .softmax = false,
            .add = false,
            .mul = false,
            .average_pool_2d = false,
            .max_pool_2d = false,
        };
    }

    pub fn supports(self: OpMask, op: tflite.BuiltinOperator) bool {
        return switch (op) {
            .conv_2d => self.conv_2d,
            .depthwise_conv_2d => self.depthwise_conv_2d,
            .fully_connected => self.fully_connected,
            .reshape => self.reshape,
            .softmax => self.softmax,
            .add => self.add,
            .mul => self.mul,
            .average_pool_2d => self.average_pool_2d,
            .max_pool_2d => self.max_pool_2d,
            else => false,
        };
    }
};

/// Type-erased Ethos-U55 job dispatcher hook (can wrap `mmio.Driver(VolatileBus)`,
/// `mmio.Driver(*MockBus)`, or a C `ra8_npu` callback).
pub const NpuDispatcher = struct {
    ctx: *anyopaque,
    dispatch_fn: *const fn (ctx: *anyopaque, job: mmio.Job) mmio.Error!mmio.Status,

    pub fn fromDriver(comptime Bus: type, driver: *mmio.Driver(Bus)) NpuDispatcher {
        const Adapter = struct {
            fn call(raw: *anyopaque, job: mmio.Job) mmio.Error!mmio.Status {
                const drv: *mmio.Driver(Bus) = @ptrCast(@alignCast(raw));
                return drv.dispatch(job, mmio.default_job_polls);
            }
        };
        return .{
            .ctx = @ptrCast(driver),
            .dispatch_fn = Adapter.call,
        };
    }

    pub fn dispatch(self: NpuDispatcher, job: mmio.Job) mmio.Error!mmio.Status {
        return self.dispatch_fn(self.ctx, job);
    }
};

pub const Config = struct {
    /// Whether `"ethos-u"` custom operators are permitted (false on non-NPU targets).
    allow_npu: bool = false,
    /// Enabled CPU fallback builtin operators.
    enabled_ops: OpMask = OpMask.all(),
    /// Optional Vela command-stream patch config applied before MMIO submission.
    patch_config: ?vela.PatchConfig = null,
    /// Caller-provided static buffer for patched command streams (when `patch_config != null`).
    patch_buffer: ?[]u8 = null,
};

const TensorBinding = struct {
    is_const: bool = false,
    const_slice: []const u8 = &.{},
    arena_offset: usize = 0,
    byte_len: usize = 0,
};

pub const Interpreter = struct {
    model: tflite.Model,
    subgraph: tflite.SubGraph,
    arena: []u8,
    arena_used: usize,
    tensor_count: usize,
    bindings: [max_tensors]TensorBinding,
    config: Config,
    npu_dispatches: usize = 0,

    /// Parse `model_bytes`, verify operator registrations, and plan static
    /// 16-byte-aligned tensor slots inside `arena`. Zero heap allocations.
    pub fn init(model_bytes: []const u8, arena: []u8, config: Config) Error!Interpreter {
        const model = try tflite.Model.parse(model_bytes);
        if ((try model.subgraphCount()) == 0) return error.NoSubgraphs;
        const sg = try model.subgraph(0);
        const t_count = try sg.tensorCount();
        if (t_count > max_tensors) return error.TooManyTensors;

        // 1. Validate all operators up front before claiming allocation success.
        const op_count = try sg.operatorCount();
        const opcode_count = try model.operatorCodeCount();
        var op_i: usize = 0;
        while (op_i < op_count) : (op_i += 1) {
            const op = try sg.operator(op_i);
            const code_idx: usize = @intCast(try op.opcodeIndex());
            if (code_idx >= opcode_count) return error.InvalidIndex;
            const code = try model.operatorCode(code_idx);
            if (try code.isEthosU()) {
                if (!config.allow_npu) return error.UnregisteredOperator;
                continue;
            }
            const builtin = try code.builtinCode();
            if (builtin == .custom) return error.UnregisteredOperator;
            if (!config.enabled_ops.supports(builtin)) return error.UnregisteredOperator;
        }

        // 2. Check for Vela OfflineMemoryAllocation metadata.
        const offline_alloc: ?vela.OfflineAlloc = blk: {
            const meta = (try model.findMetadataBuffer(vela.offline_alloc_metadata_name)) orelse
                break :blk null;
            const parsed = try vela.OfflineAlloc.parse(meta);
            break :blk if (parsed.subgraph_index == 0) parsed else null;
        };

        // 3. Plan static arena placements for all runtime tensors.
        var bindings: [max_tensors]TensorBinding = undefined;
        for (0..max_tensors) |i| bindings[i] = .{};

        var arena_cursor: usize = 0;
        var has_offline_scratch = false;
        var offline_base: usize = 0;

        // First pass: check if OfflineMemoryAllocation places tensors relative to a shared scratch base.
        if (offline_alloc) |oa| {
            var max_end: usize = 0;
            for (0..t_count) |ti| {
                const t = try sg.tensor(ti);
                const buf_idx: usize = @intCast(try t.bufferIndex());
                const cdata = if (buf_idx < try model.bufferCount())
                    try model.bufferData(buf_idx)
                else
                    return error.InvalidIndex;
                if (cdata.len > 0) continue;
                if (ti < oa.tensor_count) {
                    const off = try oa.offsetOf(ti);
                    if (off >= 0) {
                        const sz = try t.byteSize();
                        const end = std.math.add(usize, @intCast(off), sz) catch
                            return error.ArithmeticOverflow;
                        if (end > max_end) max_end = end;
                        has_offline_scratch = true;
                    }
                }
            }
            if (has_offline_scratch) {
                offline_base = 0;
                arena_cursor = try alignUp(max_end, arena_align);
                if (arena_cursor > arena.len) return error.ArenaTooSmall;
            }
        }

        for (0..t_count) |ti| {
            const t = try sg.tensor(ti);
            const buf_idx: usize = @intCast(try t.bufferIndex());
            if (buf_idx >= try model.bufferCount()) return error.InvalidIndex;
            const cdata = try model.bufferData(buf_idx);
            const sz = try t.byteSize();

            if (cdata.len > 0) {
                if (cdata.len < sz) return error.ConstantBufferTooSmall;
                bindings[ti] = .{
                    .is_const = true,
                    .const_slice = cdata,
                    .byte_len = cdata.len,
                };
            } else {
                var off_chosen: ?usize = null;
                if (has_offline_scratch) {
                    if (offline_alloc) |oa| {
                        if (ti < oa.tensor_count) {
                            const off = try oa.offsetOf(ti);
                            if (off >= 0) off_chosen = offline_base + @as(usize, @intCast(off));
                        }
                    }
                }
                if (off_chosen) |off| {
                    const end = std.math.add(usize, off, sz) catch return error.ArithmeticOverflow;
                    if (end > arena.len) return error.ArenaTooSmall;
                    bindings[ti] = .{
                        .is_const = false,
                        .arena_offset = off,
                        .byte_len = sz,
                    };
                } else {
                    const aligned = try alignUp(arena_cursor, arena_align);
                    const end = std.math.add(usize, aligned, sz) catch return error.ArithmeticOverflow;
                    if (end > arena.len) return error.ArenaTooSmall;
                    bindings[ti] = .{
                        .is_const = false,
                        .arena_offset = aligned,
                        .byte_len = sz,
                    };
                    arena_cursor = end;
                }
            }
        }

        return .{
            .model = model,
            .subgraph = sg,
            .arena = arena,
            .arena_used = arena_cursor,
            .tensor_count = t_count,
            .bindings = bindings,
            .config = config,
        };
    }

    pub fn arenaUsedBytes(self: *const Interpreter) usize {
        return self.arena_used;
    }

    /// Return the mutable byte slice for subgraph input `input_pos`.
    pub fn inputBytes(self: *Interpreter, input_pos: usize) Error![]u8 {
        const ins = (try self.subgraph.inputs()) orelse return error.InvalidIndex;
        const tid = try ins.get(input_pos);
        return self.tensorMutBytes(tid);
    }

    /// Return the read-only byte slice for subgraph output `output_pos`.
    pub fn outputBytes(self: *const Interpreter, output_pos: usize) Error![]const u8 {
        const outs = (try self.subgraph.outputs()) orelse return error.InvalidIndex;
        const tid = try outs.get(output_pos);
        return self.tensorConstBytes(tid);
    }

    pub fn tensorConstBytes(self: *const Interpreter, tensor_id: i32) Error![]const u8 {
        if (tensor_id < 0) return error.InvalidIndex;
        const idx: usize = @intCast(tensor_id);
        if (idx >= self.tensor_count) return error.InvalidIndex;
        const b = self.bindings[idx];
        if (b.is_const) return b.const_slice;
        return self.arena[b.arena_offset .. b.arena_offset + b.byte_len];
    }

    pub fn tensorMutBytes(self: *Interpreter, tensor_id: i32) Error![]u8 {
        if (tensor_id < 0) return error.InvalidIndex;
        const idx: usize = @intCast(tensor_id);
        if (idx >= self.tensor_count) return error.InvalidIndex;
        const b = self.bindings[idx];
        if (b.is_const) return error.InvalidTensorBinding;
        return self.arena[b.arena_offset .. b.arena_offset + b.byte_len];
    }

    /// Execute every operator in subgraph 0 in order. Pass a `NpuDispatcher`
    /// when the graph includes `"ethos-u"` custom nodes, or `null` for CPU-only.
    pub fn invoke(self: *Interpreter, npu: ?NpuDispatcher) Error!void {
        const op_count = try self.subgraph.operatorCount();
        var op_i: usize = 0;
        while (op_i < op_count) : (op_i += 1) {
            const op = try self.subgraph.operator(op_i);
            const code = try self.model.operatorCode(@intCast(try op.opcodeIndex()));
            if (try code.isEthosU()) {
                try self.execEthosU(op, npu);
                continue;
            }
            const builtin = try code.builtinCode();
            switch (builtin) {
                .conv_2d => try self.execConv2D(op),
                .depthwise_conv_2d => try self.execDepthwiseConv2D(op),
                .fully_connected => try self.execFullyConnected(op),
                .reshape => try self.execReshape(op),
                .softmax => try self.execSoftmax(op),
                .add => try self.execBinary(op, true),
                .mul => try self.execBinary(op, false),
                .average_pool_2d => try self.execPool2D(op, true),
                .max_pool_2d => try self.execPool2D(op, false),
                else => return error.UnsupportedOperator,
            }
        }
    }

    fn execEthosU(self: *Interpreter, op: tflite.Operator, npu_opt: ?NpuDispatcher) Error!void {
        const dispatcher = npu_opt orelse return error.NpuNotConfigured;
        const ins = (try op.inputs()) orelse return error.InvalidTensorBinding;
        const outs = (try op.outputs()) orelse return error.InvalidTensorBinding;
        if (ins.len() < 1) return error.InvalidTensorBinding;

        // Input 0 is the Vela COP1 driver payload tensor.
        const payload = try self.tensorConstBytes(try ins.get(0));
        const cop1 = try vela.unwrapCop1(payload);
        var stream = cop1.command_stream;

        if (self.config.patch_config) |pcfg| {
            const pbuf = self.config.patch_buffer orelse return error.PatchBufferRequired;
            const report = try vela.patchCommandStream(stream, pbuf, pcfg);
            stream = pbuf[0..report.bytes_written];
        } else {
            _ = try vela.validateCommandStream(stream);
        }

        // Bind inputs[1..] then outputs[0..] into BASEP0..7 (matching ra8_ethosu_kernel.cc).
        var job = mmio.Job{
            .cmd_stream_addr = @intFromPtr(stream.ptr),
            .cmd_stream_bytes = std.math.cast(u32, stream.len) orelse return error.ArithmeticOverflow,
            .region_count = 0,
        };
        const total_regions = std.math.add(usize, ins.len() - 1, outs.len()) catch return error.TooManyRegions;
        if (total_regions > mmio.max_regions) return error.TooManyRegions;
        var i: usize = 1;
        while (i < ins.len()) : (i += 1) {
            const tid = try ins.get(i);
            const slice = try self.tensorConstBytes(tid);
            job.region_base[job.region_count] = @intFromPtr(slice.ptr);
            job.region_count += 1;
        }
        var o: usize = 0;
        while (o < outs.len()) : (o += 1) {
            const tid = try outs.get(o);
            const slice = try self.tensorMutBytes(tid);
            job.region_base[job.region_count] = @intFromPtr(slice.ptr);
            job.region_count += 1;
        }

        _ = try dispatcher.dispatch(job);
        self.npu_dispatches += 1;
    }

    fn tensorAt(self: *const Interpreter, tid: i32) Error!tflite.Tensor {
        if (tid < 0) return error.InvalidIndex;
        return self.subgraph.tensor(@intCast(tid));
    }

    fn loadFilterQuant(
        tensor: tflite.Tensor,
        scales_buf: *[max_channels]f32,
        zps_buf: *[max_channels]i32,
    ) Error!ops.QuantParams {
        const q = (try tensor.quantization()) orelse {
            scales_buf[0] = 1.0;
            zps_buf[0] = 0;
            return .{ .scales = scales_buf[0..1], .zero_points = zps_buf[0..1] };
        };
        const s_len: usize = blk: {
            const sv = (try q.scales()) orelse {
                scales_buf[0] = 1.0;
                break :blk 1;
            };
            if (sv.len() == 0) {
                scales_buf[0] = 1.0;
                break :blk 1;
            }
            if (sv.len() > max_channels) return error.TooManyChannels;
            for (0..sv.len()) |i| scales_buf[i] = try sv.get(i);
            break :blk sv.len();
        };
        const z_len: usize = blk: {
            const zv = (try q.zeroPoints()) orelse {
                zps_buf[0] = 0;
                break :blk 1;
            };
            if (zv.len() == 0) {
                zps_buf[0] = 0;
                break :blk 1;
            }
            if (zv.len() > max_channels) return error.TooManyChannels;
            for (0..zv.len()) |i| {
                zps_buf[i] = std.math.cast(i32, try zv.get(i)) orelse return error.ArithmeticOverflow;
            }
            break :blk zv.len();
        };
        return .{ .scales = scales_buf[0..s_len], .zero_points = zps_buf[0..z_len] };
    }

    fn loadBias(self: *const Interpreter, tid: i32, out_c: usize, buf: *[max_channels]i32) Error!?[]const i32 {
        if (tid < 0) return null;
        if (out_c > max_channels) return error.TooManyChannels;
        const b_tensor = try self.tensorAt(tid);
        if ((try b_tensor.tensorType()) != .int32) return error.UnsupportedType;
        const raw = try self.tensorConstBytes(tid);
        if (raw.len < out_c * 4) return error.BufferTooSmall;
        for (0..out_c) |i| {
            buf[i] = std.mem.readInt(i32, raw[i * 4 ..][0..4], .little);
        }
        return buf[0..out_c];
    }

    fn scalarQuant(tensor: tflite.Tensor) Error!struct { scale: f32, zp: i32 } {
        const q = (try tensor.quantization()) orelse return .{ .scale = 1.0, .zp = 0 };
        return .{
            .scale = try q.scaleForChannel(0),
            .zp = try q.zeroPointForChannel(0),
        };
    }

    fn execConv2D(self: *Interpreter, op: tflite.Operator) Error!void {
        const ins = (try op.inputs()) orelse return error.InvalidTensorBinding;
        const outs = (try op.outputs()) orelse return error.InvalidTensorBinding;
        if (ins.len() < 2 or outs.len() < 1) return error.InvalidTensorBinding;

        const in_id = try ins.get(0);
        const f_id = try ins.get(1);
        const b_id: i32 = if (ins.len() >= 3) try ins.get(2) else -1;
        const out_id = try outs.get(0);

        const in_tensor = try self.tensorAt(in_id);
        const filter_tensor = try self.tensorAt(f_id);
        const out_tensor = try self.tensorAt(out_id);
        const opt = try op.conv2dOptions();
        if (opt.stride_h <= 0 or opt.stride_w <= 0 or opt.dilation_h <= 0 or opt.dilation_w <= 0) {
            return error.InvalidParam;
        }

        var scales: [max_channels]f32 = undefined;
        var zps: [max_channels]i32 = undefined;
        var bias_buf: [max_channels]i32 = undefined;

        const f_shape = try filter_tensor.shape4D();
        const in_q = try scalarQuant(in_tensor);
        const out_q = try scalarQuant(out_tensor);
        const f_q = try loadFilterQuant(filter_tensor, &scales, &zps);
        const bias = try self.loadBias(b_id, f_shape[0], &bias_buf);

        const params = ops.Conv2DParams{
            .in_shape = try in_tensor.shape4D(),
            .filter_shape = f_shape,
            .out_shape = try out_tensor.shape4D(),
            .stride_h = @intCast(opt.stride_h),
            .stride_w = @intCast(opt.stride_w),
            .dilation_h = @intCast(opt.dilation_h),
            .dilation_w = @intCast(opt.dilation_w),
            .padding = opt.padding,
            .activation = opt.activation,
            .in_scale = in_q.scale,
            .in_zp = in_q.zp,
            .filter_quant = f_q,
            .out_scale = out_q.scale,
            .out_zp = out_q.zp,
        };

        const in_type = try in_tensor.tensorType();
        if ((try filter_tensor.tensorType()) != in_type or (try out_tensor.tensorType()) != in_type) {
            return error.UnsupportedType;
        }
        const in_raw = try self.tensorConstBytes(in_id);
        const f_raw = try self.tensorConstBytes(f_id);
        const out_raw = try self.tensorMutBytes(out_id);
        switch (in_type) {
            .int8 => try ops.conv2d(i8, @ptrCast(in_raw), @ptrCast(f_raw), bias, @ptrCast(out_raw), params),
            .uint8 => try ops.conv2d(u8, in_raw, f_raw, bias, out_raw, params),
            else => return error.UnsupportedType,
        }
    }

    fn execDepthwiseConv2D(self: *Interpreter, op: tflite.Operator) Error!void {
        const ins = (try op.inputs()) orelse return error.InvalidTensorBinding;
        const outs = (try op.outputs()) orelse return error.InvalidTensorBinding;
        if (ins.len() < 2 or outs.len() < 1) return error.InvalidTensorBinding;

        const in_id = try ins.get(0);
        const f_id = try ins.get(1);
        const b_id: i32 = if (ins.len() >= 3) try ins.get(2) else -1;
        const out_id = try outs.get(0);

        const in_tensor = try self.tensorAt(in_id);
        const filter_tensor = try self.tensorAt(f_id);
        const out_tensor = try self.tensorAt(out_id);
        const opt = try op.depthwiseConv2dOptions();
        if (opt.stride_h <= 0 or opt.stride_w <= 0 or opt.depth_multiplier <= 0) {
            return error.InvalidParam;
        }

        var scales: [max_channels]f32 = undefined;
        var zps: [max_channels]i32 = undefined;
        var bias_buf: [max_channels]i32 = undefined;

        const f_shape = try filter_tensor.shape4D();
        const in_q = try scalarQuant(in_tensor);
        const out_q = try scalarQuant(out_tensor);
        const f_q = try loadFilterQuant(filter_tensor, &scales, &zps);
        const bias = try self.loadBias(b_id, f_shape[3], &bias_buf);

        const params = ops.DepthwiseConv2DParams{
            .in_shape = try in_tensor.shape4D(),
            .filter_shape = f_shape,
            .out_shape = try out_tensor.shape4D(),
            .depth_multiplier = @intCast(opt.depth_multiplier),
            .stride_h = @intCast(opt.stride_h),
            .stride_w = @intCast(opt.stride_w),
            .dilation_h = @intCast(@max(opt.dilation_h, 1)),
            .dilation_w = @intCast(@max(opt.dilation_w, 1)),
            .padding = opt.padding,
            .activation = opt.activation,
            .in_scale = in_q.scale,
            .in_zp = in_q.zp,
            .filter_quant = f_q,
            .out_scale = out_q.scale,
            .out_zp = out_q.zp,
        };

        const in_type = try in_tensor.tensorType();
        if ((try filter_tensor.tensorType()) != in_type or (try out_tensor.tensorType()) != in_type) {
            return error.UnsupportedType;
        }
        const in_raw = try self.tensorConstBytes(in_id);
        const f_raw = try self.tensorConstBytes(f_id);
        const out_raw = try self.tensorMutBytes(out_id);
        switch (in_type) {
            .int8 => try ops.depthwiseConv2d(i8, @ptrCast(in_raw), @ptrCast(f_raw), bias, @ptrCast(out_raw), params),
            .uint8 => try ops.depthwiseConv2d(u8, in_raw, f_raw, bias, out_raw, params),
            else => return error.UnsupportedType,
        }
    }

    fn execFullyConnected(self: *Interpreter, op: tflite.Operator) Error!void {
        const ins = (try op.inputs()) orelse return error.InvalidTensorBinding;
        const outs = (try op.outputs()) orelse return error.InvalidTensorBinding;
        if (ins.len() < 2 or outs.len() < 1) return error.InvalidTensorBinding;

        const in_id = try ins.get(0);
        const w_id = try ins.get(1);
        const b_id: i32 = if (ins.len() >= 3) try ins.get(2) else -1;
        const out_id = try outs.get(0);

        const in_tensor = try self.tensorAt(in_id);
        const weight_tensor = try self.tensorAt(w_id);
        const out_tensor = try self.tensorAt(out_id);
        const opt = try op.fullyConnectedOptions();

        const w_shape = (try weight_tensor.shape()) orelse return error.InvalidShape;
        if (w_shape.len() != 2) return error.InvalidShape;
        const out_dim_i = try w_shape.get(0);
        const in_dim_i = try w_shape.get(1);
        if (out_dim_i <= 0 or in_dim_i <= 0) return error.InvalidShape;
        const out_dim: usize = @intCast(out_dim_i);
        const in_dim: usize = @intCast(in_dim_i);
        const in_total = try in_tensor.elementCount();
        if (in_total % in_dim != 0) return error.InvalidShape;
        const batches = in_total / in_dim;

        var scales: [max_channels]f32 = undefined;
        var zps: [max_channels]i32 = undefined;
        var bias_buf: [max_channels]i32 = undefined;

        const in_q = try scalarQuant(in_tensor);
        const out_q = try scalarQuant(out_tensor);
        const f_q = try loadFilterQuant(weight_tensor, &scales, &zps);
        const bias = try self.loadBias(b_id, out_dim, &bias_buf);

        const params = ops.FullyConnectedParams{
            .batches = batches,
            .in_dim = in_dim,
            .out_dim = out_dim,
            .activation = opt.activation,
            .in_scale = in_q.scale,
            .in_zp = in_q.zp,
            .filter_quant = f_q,
            .out_scale = out_q.scale,
            .out_zp = out_q.zp,
        };

        const in_type = try in_tensor.tensorType();
        if ((try weight_tensor.tensorType()) != in_type or (try out_tensor.tensorType()) != in_type) {
            return error.UnsupportedType;
        }
        const expected_out = std.math.mul(usize, batches, out_dim) catch return error.ArithmeticOverflow;
        if ((try out_tensor.elementCount()) != expected_out) return error.InvalidShape;
        const in_raw = try self.tensorConstBytes(in_id);
        const w_raw = try self.tensorConstBytes(w_id);
        const out_raw = try self.tensorMutBytes(out_id);
        switch (in_type) {
            .int8 => try ops.fullyConnected(i8, @ptrCast(in_raw), @ptrCast(w_raw), bias, @ptrCast(out_raw), params),
            .uint8 => try ops.fullyConnected(u8, in_raw, w_raw, bias, out_raw, params),
            else => return error.UnsupportedType,
        }
    }

    fn execReshape(self: *Interpreter, op: tflite.Operator) Error!void {
        const ins = (try op.inputs()) orelse return error.InvalidTensorBinding;
        const outs = (try op.outputs()) orelse return error.InvalidTensorBinding;
        if (ins.len() < 1 or outs.len() < 1) return error.InvalidTensorBinding;
        const in_raw = try self.tensorConstBytes(try ins.get(0));
        const out_raw = try self.tensorMutBytes(try outs.get(0));
        try ops.reshapeBytes(in_raw, out_raw);
    }

    fn execSoftmax(self: *Interpreter, op: tflite.Operator) Error!void {
        const ins = (try op.inputs()) orelse return error.InvalidTensorBinding;
        const outs = (try op.outputs()) orelse return error.InvalidTensorBinding;
        if (ins.len() < 1 or outs.len() < 1) return error.InvalidTensorBinding;

        const in_id = try ins.get(0);
        const out_id = try outs.get(0);
        const in_tensor = try self.tensorAt(in_id);
        const out_tensor = try self.tensorAt(out_id);
        const opt = try op.softmaxOptions();
        const in_q = try scalarQuant(in_tensor);
        const out_q = try scalarQuant(out_tensor);

        const shape = (try in_tensor.shape()) orelse return error.InvalidShape;
        if (shape.len() == 0) return error.InvalidShape;
        const depth_i = try shape.get(shape.len() - 1);
        if (depth_i <= 0) return error.InvalidShape;
        const depth: usize = @intCast(depth_i);
        const total = try in_tensor.elementCount();
        const outer = total / depth;

        const in_type = try in_tensor.tensorType();
        if ((try out_tensor.tensorType()) != in_type) return error.UnsupportedType;
        if ((try out_tensor.elementCount()) != total) return error.InvalidShape;
        const in_raw = try self.tensorConstBytes(in_id);
        const out_raw = try self.tensorMutBytes(out_id);
        switch (in_type) {
            .int8 => try ops.softmax(i8, @ptrCast(in_raw), @ptrCast(out_raw), outer, depth, in_q.scale, out_q.scale, out_q.zp, opt.beta),
            .uint8 => try ops.softmax(u8, in_raw, out_raw, outer, depth, in_q.scale, out_q.scale, out_q.zp, opt.beta),
            else => return error.UnsupportedType,
        }
    }

    fn execBinary(self: *Interpreter, op: tflite.Operator, is_add: bool) Error!void {
        const ins = (try op.inputs()) orelse return error.InvalidTensorBinding;
        const outs = (try op.outputs()) orelse return error.InvalidTensorBinding;
        if (ins.len() < 2 or outs.len() < 1) return error.InvalidTensorBinding;

        const a_id = try ins.get(0);
        const b_id = try ins.get(1);
        const out_id = try outs.get(0);
        const a_tensor = try self.tensorAt(a_id);
        const b_tensor = try self.tensorAt(b_id);
        const out_tensor = try self.tensorAt(out_id);
        if ((try a_tensor.tensorType()) != .int8 or (try b_tensor.tensorType()) != .int8 or (try out_tensor.tensorType()) != .int8) return error.UnsupportedType;

        const a_q = try scalarQuant(a_tensor);
        const b_q = try scalarQuant(b_tensor);
        const out_q = try scalarQuant(out_tensor);
        const act = if (is_add) try op.addActivation() else try op.mulActivation();

        const p = ops.BinaryParams{
            .a_scale = a_q.scale,
            .a_zp = a_q.zp,
            .b_scale = b_q.scale,
            .b_zp = b_q.zp,
            .out_scale = out_q.scale,
            .out_zp = out_q.zp,
            .activation = act,
        };
        const a_raw = try self.tensorConstBytes(a_id);
        const b_raw = try self.tensorConstBytes(b_id);
        const out_raw = try self.tensorMutBytes(out_id);
        if (is_add) {
            try ops.addInt8(@ptrCast(a_raw), @ptrCast(b_raw), @ptrCast(out_raw), p);
        } else {
            try ops.mulInt8(@ptrCast(a_raw), @ptrCast(b_raw), @ptrCast(out_raw), p);
        }
    }

    fn execPool2D(self: *Interpreter, op: tflite.Operator, is_avg: bool) Error!void {
        const ins = (try op.inputs()) orelse return error.InvalidTensorBinding;
        const outs = (try op.outputs()) orelse return error.InvalidTensorBinding;
        if (ins.len() < 1 or outs.len() < 1) return error.InvalidTensorBinding;

        const in_id = try ins.get(0);
        const out_id = try outs.get(0);
        const in_tensor = try self.tensorAt(in_id);
        const out_tensor = try self.tensorAt(out_id);
        if ((try in_tensor.tensorType()) != .int8 or (try out_tensor.tensorType()) != .int8) return error.UnsupportedType;

        const opt = try op.pool2dOptions();
        if (opt.filter_h <= 0 or opt.filter_w <= 0 or opt.stride_h <= 0 or opt.stride_w <= 0) {
            return error.InvalidParam;
        }
        const out_q = try scalarQuant(out_tensor);
        const p = ops.Pool2DParams{
            .in_shape = try in_tensor.shape4D(),
            .out_shape = try out_tensor.shape4D(),
            .filter_h = @intCast(opt.filter_h),
            .filter_w = @intCast(opt.filter_w),
            .stride_h = @intCast(opt.stride_h),
            .stride_w = @intCast(opt.stride_w),
            .padding = opt.padding,
            .activation = opt.activation,
            .out_scale = out_q.scale,
            .out_zp = out_q.zp,
        };
        const in_raw = try self.tensorConstBytes(in_id);
        const out_raw = try self.tensorMutBytes(out_id);
        if (is_avg) {
            try ops.averagePool2dInt8(@ptrCast(in_raw), @ptrCast(out_raw), p);
        } else {
            try ops.maxPool2dInt8(@ptrCast(in_raw), @ptrCast(out_raw), p);
        }
    }
};

fn alignUp(val: usize, alignment: usize) Error!usize {
    const bumped = std.math.add(usize, val, alignment - 1) catch return error.ArithmeticOverflow;
    return bumped & ~(alignment - 1);
}
