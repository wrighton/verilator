// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A full_case parallel_case where no item matches fails once, as a full_case, not again as a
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
  end

  initial begin
    #5 clk = 1;
    #5 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
