// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input logic clk
);
  localparam int N = 8191;  // With clk and the guarded trigger, 129 64-bit trigger words
  int cyc = 0;
  logic [N-1:0] pins = '0;
  logic [N-1:0] q = '0;
  logic [N-1:0] exp_q = '0;
  int neg_count = 0;

`ifdef T_NEG_MEMBER
  // A class member read through a handle
  class Cls;
    bit b;
  endclass
  Cls h = new;
  `define NEG_TRIG (h == null || h.b)
  `define NEG_SET h.b = 1'b1
`else
  // A queue method
  int qu[$];
  `define NEG_TRIG (qu.size() > 1)
  `define NEG_SET qu = '{1, 2}
`endif

  genvar i;
  generate
    for (i = 0; i < N; ++i) begin : gen_q
      always_ff @(posedge pins[i]) q[i] <= ~q[i];
    end
  endgenerate

  always @(posedge `NEG_TRIG) neg_count <= neg_count + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      `NEG_SET;
    end
    else if (cyc == 1) begin
      for (int k = 0; k < N; ++k) begin
        if ((k % 3) == 0) begin
          pins[k] <= 1'b1;
          exp_q[k] <= 1'b1;
        end
      end
    end
    else if (cyc == 3) begin
      `checkh(q, exp_q);
      `checkh(neg_count, 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
