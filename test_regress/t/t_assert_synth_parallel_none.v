// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A parallel_case asserts that at most one case item matches, not that one does, which a
// full_case asserts (IEEE 1800-2023 12.5.3)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic clk = 0;
  int cyc = 0;
  // One of a and b, both, or neither by turns
  wire a = cyc[0];
  wire b = cyc[1] && !cyc[0];
  wire [1:0] ab = {a, b};
  int nmatch = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    // No item matches when cyc is a multiple of 4
    case (1'b1)  // synopsys parallel_case
      a: nmatch <= nmatch + 1;
      b: nmatch <= nmatch + 1;
    endcase
    case (1'b1)  /*verilator parallel_case*/
      a: ;
      b: ;
    endcase
    // verilator lint_off CASEINCOMPLETE
    casez (ab)  // synopsys parallel_case
      2'b1?: ;
      2'b01: ;
    endcase
    // verilator lint_on CASEINCOMPLETE
  end

  initial begin
    repeat (12) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(nmatch, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
