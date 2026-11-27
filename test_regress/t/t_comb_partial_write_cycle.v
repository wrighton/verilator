// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Combinational logic reading bits of a variable it writes other bits of, and also reading a
// whole variable on a combinational cycle back to it, is ordered and evaluated correctly

typedef struct packed {
  logic [3:0] hi;
  logic [3:0] lo;
} pair_t;

typedef struct packed {
  logic [31:0] data;
  logic [3:0] tag;
} info_t;

module t (
    input clk
);
  int cyc = 0;
  logic [3:0] in = '0;

  // Test: the high bits come from another process, the cycle closes through 'x'
  logic [7:0] v;
  logic [3:0] x;
  logic [7:0] o;
  always_comb begin
    v[3:0] = in ^ x;
    o = {v[7:4], v[3:0]};
  end
  assign v[7:4] = in + 4'd1;
  assign x = v[7:4] & 4'h5;

  // Test: as above, with members of a packed structure, two processes on the cycle
  pair_t s;
  logic [3:0] y;
  logic [3:0] z;
  logic [7:0] so;
  always_comb begin
    s.lo = in ^ z;
    so = {s.hi, s.lo};
  end
  always_comb s.hi = ~in;
  assign y = s.hi | 4'h1;
  assign z = y & 4'ha;

  // Test: a different slice read than the one written by the other process
  logic [11:0] w;
  logic [3:0] u;
  logic [3:0] wo;
  always_comb begin
    w[3:0] = in + u;
    wo = w[11:8] ^ w[3:0];
  end
  assign w[7:4] = in;
  assign w[11:8] = in - 4'd3;
  assign u = w[7:4] >> 1;

  // Test: a cycle through the bits of the process, settling in one more evaluation
  logic [7:0] c;
  logic [3:0] cx;
  logic [7:0] co;
  always_comb begin
    c[3:0] = in ^ cx;
    co = {c[7:4], c[3:0]};
  end
  assign c[7:4] = c[3:0] >> 2;
  assign cx = c[7:4] & 4'h3;

  // Test: a cycle through a wide structure and a single bit, cut at the bit, settling
  info_t info;
  logic cond;
  logic [31:0] io;
  always_comb begin
    info.data = {28'b0, in} ^ (cond ? 32'h10 : 32'h0);
    io = info.data ^ {28'b0, info.tag};
  end
  assign info.tag = in + 4'd1;
  assign cond = info.data[0];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    in <= in * 4'd5 + 4'd3;
    if (cyc > 1) begin
      `checkh(o, {in + 4'd1, in ^ ((in + 4'd1) & 4'h5)});
      `checkh(so, {~in, in ^ ((~in | 4'h1) & 4'ha)});
      `checkh(wo, (in - 4'd3) ^ (in + (in >> 1)));
      `checkh(co, {2'b0, in[3:2], in[3:2], in[1:0] ^ in[3:2]});
      `checkh(io, ({28'b0, in} ^ (in[0] ? 32'h10 : 32'h0)) ^ {28'b0, in + 4'd1});
    end
    if (cyc == 40) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
