// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The subroutine call of a match item at the end of a sequence after an unbounded delay
// '##[M:$]' (IEEE 1800-2023 16.9.2, 16.7) runs at each end point of its subsequence (16.11).
// One attempt holds 'a', on tick 10, and 'b' holds once after it, on tick 13: each property's
// item runs once, on tick 13, whether its threads go on after a match or not; and the pass
// statement of each property counting passes runs once (16.14.1, 16.14.3).

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  int calls[6];
  int callAt[6];
  int passes[6];
  function automatic void f(int k);
    ++calls[k];
    callAt[k] = cyc;
  endfunction

  wire a = cyc == 10;
  wire b = cyc == 13;
  wire c = cyc == 13;

  // verilator lint_off SIDEEFFECT
  cover property (@(posedge clk) a ##[1:$] (b, f(0)));
  cover property (@(posedge clk) a ##[2:$] (b, f(1)));
  assert property (@(posedge clk) a ##[1:$] (b, f(2))) ++passes[2];
  else;
  cover property (@(posedge clk) a ##[1:$] (b, f(3))) ++passes[3];
  assert property (@(posedge clk) a ##[0:$] (b, f(4))) ++passes[4];
  else;
  cover property (@(posedge clk) a ##[1:$] b ##0 (c, f(5)));
  // verilator lint_on SIDEEFFECT

  initial begin
    wait (cyc == 30);
    for (int k = 0; k < 6; ++k) begin
      `checkd(calls[k], 1);
      `checkd(callAt[k], 13);
    end
    `checkd(passes[2], 1);
    `checkd(passes[3], 1);
    `checkd(passes[4], 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
