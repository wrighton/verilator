// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A match item ending an operand of a sequence 'and' at the end of a property after an
// unbounded delay runs at each end point of that operand (IEEE 1800-2023 16.9.2, 16.9.5,
// 16.11), also where the other operand fails: of one attempt, a on tick 10 only, its operand
// a ##[1:$] b ends once, on tick 13, the one b
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire a = cyc == 10, b = cyc == 13, c = cyc == 10, d = cyc == 11, e = 1'b0;
  int n[5], at[5];
  function automatic void f(int k);
    ++n[k];
    at[k] = cyc;
  endfunction
  // verilator lint_off SIDEEFFECT
  assert property (@(posedge clk) (a ##[1:$] (b, f(0))) and (c ##1 d)) else;
  assert property (@(posedge clk) (c ##1 d) and (a ##[1:$] (b, f(1)))) else;
  cover property (@(posedge clk) (a ##[1:$] (b, f(2))) and (c ##1 d));
  // The other operand fails on tick 11
  assert property (@(posedge clk) (a ##[1:$] (b, f(3))) and (c ##1 e)) else;
  assert property (@(posedge clk) a |-> ((##[1:$] (b, f(4))) and (c ##1 d))) else;
  // verilator lint_on SIDEEFFECT
  always @(negedge clk) begin
    if (cyc == 40) begin
      for (int k = 0; k < 5; ++k) begin
        `checkd(n[k], 1);
        `checkd(at[k], 13);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
