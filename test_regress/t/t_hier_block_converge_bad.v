// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Some of the hierarchical blocks do not converge, while several threads evaluate them

module t (
    input clk
);
  int cyc = 0;

  always_ff @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  for (genvar i = 0; i < 4; ++i) begin : gen_sub
    Sub #(i) sub (.*);
  end
endmodule

module Sub #(
    parameter int ID
) (
    input clk,
    input int cyc
);
  /*verilator hier_block*/
  int blocks = 0;  // Blocks not to converge, a bit for each
  logic loop = 0;
  logic a = 0;
  logic b = 0;

  initial void'($value$plusargs("blocks=%d", blocks));

  always @(posedge clk) if (cyc == 5 && blocks[ID]) loop <= 1;
  always @(a or loop) if (loop) b <= ~a;
  always @(b) a <= b;
endmodule
