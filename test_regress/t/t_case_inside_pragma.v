// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Synthesis directives after 'inside' apply as before it: full_case checks that an item matches,
// parallel_case that items do not overlap

module t;
  logic clk = 0;
  int cyc = 0;
  logic [3:0] sel;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    case (sel) inside  // synopsys full_case
      [4'h0 : 4'h7]: ;
    endcase
    case (sel) inside  // synopsys parallel_case
      [4'h0 : 4'h9]: ;
      [4'h8 : 4'hf]: ;
    endcase
  end

  initial begin
    // No item matches at cycle 1, two match at cycle 2
    sel = 4'h3;
    #5 clk = 1;
    #5 clk = 0;
    sel = 4'hc;
    #5 clk = 1;
    #5 clk = 0;
    sel = 4'h8;
    #5 clk = 1;
    #5 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
