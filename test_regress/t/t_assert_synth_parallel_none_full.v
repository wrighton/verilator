// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Where no item matches, a full_case parallel_case and a priority case with parallel_case fail
// once, for their completeness, not again as a parallel_case, and so does a unique case with
// parallel_case

module t;
  logic clk = 0;
  int cyc = 0;
  wire a = cyc > 100;
  wire b = cyc > 200;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    case (1'b1)  // synopsys full_case parallel_case
      a: ;
      b: ;
    endcase
    priority case (1'b1)  // synopsys parallel_case
      a: ;
      b: ;
    endcase
    unique case (1'b1)  // synopsys parallel_case
      a: ;
      b: ;
    endcase
  end

  initial begin
    #5 clk = 1;
    #5 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
