//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic, zero-allocation FlatBuffer / `.tflite` binary builder used
//! exclusively by host unit, bounds, and parity tests.

const std = @import("std");

pub fn For(comptime tflite: type) type {
    return struct {
        pub const Builder = struct {
            buf: []u8,
            head: usize,
            vtable_slots: [32]u32 = @splat(0),
            vtable_max_field: usize = 0,
            obj_start: usize = 0,

            pub fn init(backing: []u8) Builder {
                @memset(backing, 0);
                return .{ .buf = backing, .head = backing.len };
            }

            pub fn offset(self: *const Builder) u32 {
                return @intCast(self.buf.len - self.head);
            }

            pub fn bytes(self: *const Builder) []const u8 {
                return self.buf[self.head..];
            }

            pub fn bytesMut(self: *Builder) []u8 {
                return self.buf[self.head..];
            }

            fn prep(self: *Builder, size: usize, additional: usize) void {
                const align_size = (self.buf.len - self.head + additional) % size;
                const pad = if (align_size == 0) 0 else size - align_size;
                self.head -= pad;
                @memset(self.buf[self.head .. self.head + pad], 0);
            }

            fn place(self: *Builder, comptime T: type, val: T) void {
                self.head -= @sizeOf(T);
                if (T == f32) {
                    std.mem.writeInt(u32, self.buf[self.head..][0..4], @bitCast(val), .little);
                } else if (T == bool) {
                    self.buf[self.head] = if (val) 1 else 0;
                } else {
                    std.mem.writeInt(T, self.buf[self.head..][0..@sizeOf(T)], val, .little);
                }
            }

            fn prepend(self: *Builder, comptime T: type, val: T) void {
                self.prep(@sizeOf(T), 0);
                self.place(T, val);
            }

            fn prependUOffset(self: *Builder, target: u32) void {
                self.prep(4, 0);
                const rel: u32 = (self.offset() + 4) - target;
                self.place(u32, rel);
            }

            pub fn createString(self: *Builder, s: []const u8) u32 {
                self.prep(4, s.len + 1);
                self.head -= 1;
                self.buf[self.head] = 0;
                self.head -= s.len;
                @memcpy(self.buf[self.head .. self.head + s.len], s);
                self.place(u32, @intCast(s.len));
                return self.offset();
            }

            pub fn createByteVector(self: *Builder, data: []const u8) u32 {
                self.prep(4, data.len);
                self.head -= data.len;
                @memcpy(self.buf[self.head .. self.head + data.len], data);
                self.place(u32, @intCast(data.len));
                return self.offset();
            }

            pub fn createScalarVector(self: *Builder, comptime T: type, vals: []const T) u32 {
                const elem = @sizeOf(T);
                self.prep(@max(4, elem), vals.len * elem);
                var i: usize = vals.len;
                while (i > 0) {
                    i -= 1;
                    self.place(T, vals[i]);
                }
                self.place(u32, @intCast(vals.len));
                return self.offset();
            }

            pub fn createOffsetVector(self: *Builder, offsets: []const u32) u32 {
                self.prep(4, offsets.len * 4);
                var i: usize = offsets.len;
                while (i > 0) {
                    i -= 1;
                    self.prependUOffset(offsets[i]);
                }
                self.place(u32, @intCast(offsets.len));
                return self.offset();
            }

            pub fn startTable(self: *Builder, num_fields: usize) void {
                @memset(self.vtable_slots[0..num_fields], 0);
                self.vtable_max_field = num_fields;
                self.obj_start = self.offset();
            }

            pub fn addScalar(self: *Builder, field_idx: usize, comptime T: type, val: T) void {
                self.prepend(T, val);
                self.vtable_slots[field_idx] = self.offset();
            }

            pub fn addOffset(self: *Builder, field_idx: usize, target: u32) void {
                if (target == 0) return;
                self.prependUOffset(target);
                self.vtable_slots[field_idx] = self.offset();
            }

            pub fn endTable(self: *Builder) u32 {
                self.prep(4, 0);
                self.place(i32, 0); // placeholder for soffset to vtable
                const table_pos = self.offset();
                const table_len: u16 = @intCast(table_pos - self.obj_start);

                const vt_len: u16 = @intCast(4 + self.vtable_max_field * 2);
                var i: usize = self.vtable_max_field;
                while (i > 0) {
                    i -= 1;
                    const slot = self.vtable_slots[i];
                    const rel: u16 = if (slot == 0) 0 else @intCast(table_pos - slot);
                    self.place(u16, rel);
                }
                self.place(u16, table_len);
                self.place(u16, vt_len);
                const vt_pos = self.offset();

                // Patch soffset at table_pos: table_pos - vtable_pos (positive means vtable precedes table).
                const soff: i32 = @intCast(@as(i64, vt_pos) - @as(i64, table_pos));
                const table_byte_pos = self.buf.len - table_pos;
                std.mem.writeInt(i32, self.buf[table_byte_pos..][0..4], soff, .little);
                return table_pos;
            }

            pub fn finish(self: *Builder, root_table: u32, ident: *const [4]u8) []const u8 {
                self.prep(4, 8);
                self.head -= 4;
                @memcpy(self.buf[self.head .. self.head + 4], ident);
                self.prependUOffset(root_table);
                return self.bytes();
            }

            // --- TFLite schema v3 convenience builders ---

            pub fn createBuffer(self: *Builder, data: []const u8) u32 {
                const d_off = if (data.len > 0) self.createByteVector(data) else 0;
                self.startTable(1);
                if (d_off != 0) self.addOffset(0, d_off);
                return self.endTable();
            }

            pub fn createQuant(self: *Builder, scales: []const f32, zps: []const i64, qdim: i32) u32 {
                const s_off = self.createScalarVector(f32, scales);
                const z_off = self.createScalarVector(i64, zps);
                self.startTable(7);
                self.addOffset(2, s_off); // VT_SCALE = 8 -> field 2
                self.addOffset(3, z_off); // VT_ZERO_POINT = 10 -> field 3
                self.addScalar(6, i32, qdim); // VT_QUANTIZED_DIMENSION = 16 -> field 6
                return self.endTable();
            }

            pub fn createTensor(
                self: *Builder,
                shape: []const i32,
                ty: tflite.TensorType,
                buffer_idx: u32,
                name: []const u8,
                quant_off: u32,
            ) u32 {
                const sh_off = self.createScalarVector(i32, shape);
                const name_off = self.createString(name);
                self.startTable(6);
                self.addOffset(0, sh_off); // VT_SHAPE = 4
                self.addScalar(1, i8, @backingInt(ty)); // VT_TYPE = 6
                self.addScalar(2, u32, buffer_idx); // VT_BUFFER = 8
                self.addOffset(3, name_off); // VT_NAME = 10
                if (quant_off != 0) self.addOffset(4, quant_off); // VT_QUANTIZATION = 12
                return self.endTable();
            }

            pub fn createOperatorCode(self: *Builder, builtin: tflite.BuiltinOperator, custom: ?[]const u8) u32 {
                const c_off = if (custom) |c| self.createString(c) else 0;
                self.startTable(4);
                const raw: i32 = @backingInt(builtin);
                const dep: i8 = if (raw < 127) @intCast(raw) else 127;
                self.addScalar(0, i8, dep); // VT_DEPRECATED_BUILTIN_CODE = 4
                if (c_off != 0) self.addOffset(1, c_off); // VT_CUSTOM_CODE = 6
                self.addScalar(2, i32, 1); // VT_VERSION = 8
                self.addScalar(3, i32, raw); // VT_BUILTIN_CODE = 10
                return self.endTable();
            }

            pub fn createConv2DOptions(
                self: *Builder,
                padding: tflite.Padding,
                stride_w: i32,
                stride_h: i32,
                activation: tflite.Activation,
            ) u32 {
                self.startTable(6);
                self.addScalar(0, i8, @backingInt(padding));
                self.addScalar(1, i32, stride_w);
                self.addScalar(2, i32, stride_h);
                self.addScalar(3, i8, @backingInt(activation));
                self.addScalar(4, i32, 1);
                self.addScalar(5, i32, 1);
                return self.endTable();
            }

            pub fn createReshapeOptions(self: *Builder, new_shape: []const i32) u32 {
                const v_off = self.createScalarVector(i32, new_shape);
                self.startTable(1);
                self.addOffset(0, v_off);
                return self.endTable();
            }

            pub fn createSoftmaxOptions(self: *Builder, beta: f32) u32 {
                self.startTable(1);
                self.addScalar(0, f32, beta);
                return self.endTable();
            }

            pub fn createDepthwiseConv2DOptions(
                self: *Builder,
                padding: tflite.Padding,
                stride_w: i32,
                stride_h: i32,
                depth_mult: i32,
                activation: tflite.Activation,
            ) u32 {
                self.startTable(7);
                self.addScalar(0, i8, @backingInt(padding));
                self.addScalar(1, i32, stride_w);
                self.addScalar(2, i32, stride_h);
                self.addScalar(3, i32, depth_mult);
                self.addScalar(4, i8, @backingInt(activation));
                self.addScalar(5, i32, 1);
                self.addScalar(6, i32, 1);
                return self.endTable();
            }

            pub fn createFullyConnectedOptions(self: *Builder, activation: tflite.Activation) u32 {
                self.startTable(3);
                self.addScalar(0, i8, @backingInt(activation));
                self.addScalar(1, i8, 0);
                self.addScalar(2, bool, false);
                return self.endTable();
            }

            pub fn createPool2DOptions(
                self: *Builder,
                padding: tflite.Padding,
                stride_w: i32,
                stride_h: i32,
                filter_w: i32,
                filter_h: i32,
                activation: tflite.Activation,
            ) u32 {
                self.startTable(6);
                self.addScalar(0, i8, @backingInt(padding));
                self.addScalar(1, i32, stride_w);
                self.addScalar(2, i32, stride_h);
                self.addScalar(3, i32, filter_w);
                self.addScalar(4, i32, filter_h);
                self.addScalar(5, i8, @backingInt(activation));
                return self.endTable();
            }

            pub fn createOperator(
                self: *Builder,
                opcode_idx: u32,
                inputs: []const i32,
                outputs: []const i32,
                opt_type: tflite.BuiltinOptionsType,
                opt_off: u32,
            ) u32 {
                const in_off = self.createScalarVector(i32, inputs);
                const out_off = self.createScalarVector(i32, outputs);
                self.startTable(6);
                self.addScalar(0, u32, opcode_idx); // VT_OPCODE_INDEX = 4
                self.addOffset(1, in_off); // VT_INPUTS = 6
                self.addOffset(2, out_off); // VT_OUTPUTS = 8
                if (opt_type != .none) {
                    self.addScalar(3, u8, @backingInt(opt_type)); // VT_BUILTIN_OPTIONS_TYPE = 10
                    self.addOffset(4, opt_off); // VT_BUILTIN_OPTIONS = 12
                }
                return self.endTable();
            }

            pub fn createSubGraph(
                self: *Builder,
                tensors: []const u32,
                inputs: []const i32,
                outputs: []const i32,
                operators: []const u32,
                name: []const u8,
            ) u32 {
                const t_vec = self.createOffsetVector(tensors);
                const in_vec = self.createScalarVector(i32, inputs);
                const out_vec = self.createScalarVector(i32, outputs);
                const op_vec = self.createOffsetVector(operators);
                const name_off = self.createString(name);
                self.startTable(5);
                self.addOffset(0, t_vec);
                self.addOffset(1, in_vec);
                self.addOffset(2, out_vec);
                self.addOffset(3, op_vec);
                self.addOffset(4, name_off);
                return self.endTable();
            }

            pub fn createMetadata(self: *Builder, name: []const u8, buffer_idx: u32) u32 {
                const n_off = self.createString(name);
                self.startTable(2);
                self.addOffset(0, n_off);
                self.addScalar(1, u32, buffer_idx);
                return self.endTable();
            }

            pub fn createModel(
                self: *Builder,
                opcodes: []const u32,
                subgraphs: []const u32,
                buffers: []const u32,
                metadata: []const u32,
                desc: []const u8,
            ) u32 {
                const oc_vec = self.createOffsetVector(opcodes);
                const sg_vec = self.createOffsetVector(subgraphs);
                const d_off = self.createString(desc);
                const buf_vec = self.createOffsetVector(buffers);
                const meta_vec = if (metadata.len > 0) self.createOffsetVector(metadata) else 0;
                self.startTable(7);
                self.addScalar(0, u32, tflite.expected_schema_version); // VT_VERSION = 4
                self.addOffset(1, oc_vec); // VT_OPERATOR_CODES = 6
                self.addOffset(2, sg_vec); // VT_SUBGRAPHS = 8
                self.addOffset(3, d_off); // VT_DESCRIPTION = 10
                self.addOffset(4, buf_vec); // VT_BUFFERS = 12
                if (meta_vec != 0) self.addOffset(6, meta_vec); // VT_METADATA = 16
                return self.endTable();
            }
        };
    };
}
