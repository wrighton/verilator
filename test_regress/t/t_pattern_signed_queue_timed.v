// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// verilator lint_off WIDTHEXPAND

// A signed packed pattern as an operand of a conditional item of a queue concatenation is one
// signed element (IEEE 1800-2023 10.9, 10.10), also after a timing control and in a clocked process

typedef logic signed [7:0] s8_t;

module t;
  int q[$];
  int r[$];
  logic clk = 1'b0;
  bit c = 1'b1;

  always @(posedge clk)
    r <= {
      r, c ? s8_t'{default: 1'b1} : s8_t'{6: 1'b1, 1: 1'b1, default: 1'b0}
    };

  initial begin
    q = {1};
    #1;
    q = {c ? s8_t'{default: 1'b1} : s8_t'{6: 1'b1, 1: 1'b1, default: 1'b0}, q};
    q = {q, c ? s8_t'{7: 1'b1, default: 1'b0} : 8'sh42};
    `checkd(q.size(), 3);
    `checkd(q[0], -1);
    `checkd(q[1], 1);
    `checkd(q[2], -128);
    #1 clk = 1'b1;
    #1 clk = 1'b0;
    c = 1'b0;
    #1 clk = 1'b1;
    #1;
    `checkd(r.size(), 2);
    `checkd(r[0], -1);
    `checkd(r[1], 66);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
