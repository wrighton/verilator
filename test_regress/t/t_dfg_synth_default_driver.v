// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic c;
  logic a;

  // verilator lint_off LATCH

  // Written whole on one path, in part on the other
  logic [1:0] m;
  logic x;
  always_comb begin
    if (c) begin
      m = '1;
    end
    else begin
      m[0] = a;
      x = m[0];
    end
  end

  // The same through a packed struct member
  typedef struct packed {
    logic [1:0] hi;
    logic [1:0] lo;
  } pair_t;
  pair_t s;
  logic y;
  always_comb begin
    if (c) begin
      s.hi = '1;
    end
    else begin
      s.hi[0] = a;
      y = s.hi[0];
    end
  end

  // Written in part on both paths
  logic [3:0] w;
  logic z;
  always_comb begin
    if (c) begin
      w[1:0] = '1;
    end
    else begin
      w[0] = a;
      z = w[0];
    end
  end

  // verilator lint_on LATCH

  initial begin
    // Set on the partly writing path, kept on the other
    c = 1'b0;
    a = 1'b1;
    #1;
    `checkh({x, y, z}, 3'b111);
    c = 1'b1;
    a = 1'b0;
    #1;
    `checkh({x, y, z}, 3'b111);
    c = 1'b0;
    #1;
    `checkh({x, y, z}, 3'b000);
    c = 1'b1;
    a = 1'b1;
    #1;
    `checkh({x, y, z}, 3'b000);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
