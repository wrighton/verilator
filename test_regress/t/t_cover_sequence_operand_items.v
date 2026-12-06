// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A match item ending an operand of an 'and' or 'intersect' of a cover sequence runs at the end
// of the operand, also where the sequence does not match (IEEE 1800-2023 16.11): here at the
// ends of c ##1 d on the ticks 2 and 3, once each

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire a = 0;
  wire a1 = cyc == 1;
  wire b = 1;
  wire c = cyc == 1 || cyc == 2;
  wire d = cyc == 2 || cyc == 3;

  int calls[4];
  int hits[4];
  function automatic void fin(int k);
    ++calls[k];
  endfunction
  // verilator lint_off SIDEEFFECT
  // Never matching
  cover sequence (@(posedge clk) (a ##1 b) and (c ##1 (d, fin(0)))) ++hits[0];
  cover sequence (@(posedge clk) (a ##1 b) intersect (c ##1 (d, fin(1)))) ++hits[1];
  // Matching once, on tick 2
  cover sequence (@(posedge clk) (a1 ##1 b) and (c ##1 (d, fin(2)))) ++hits[2];
  cover sequence (@(posedge clk) (a1 ##1 b) intersect (c ##1 (d, fin(3)))) ++hits[3];
  // verilator lint_on SIDEEFFECT

  initial begin
    repeat (8) @(negedge clk);
    for (int k = 0; k < 4; ++k) `checkd(calls[k], 2);
    `checkd(hits[0], 0);
    `checkd(hits[1], 0);
    `checkd(hits[2], 1);
    `checkd(hits[3], 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
