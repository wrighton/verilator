// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A negation of a weak sequence fails at the end of simulation once for each attempt whose
// operand is still pending there, as that operand holds there (IEEE 1800-2023 16.12.3, F.5.3.2)

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  bit a = 1, b = 0, c = 1;
  // Ticks at 5, 15 and 25 and the end at 28; the failures at 28 are of attempts pending at the
  // end, the others of matches of the operand
  `define ROW(name, prop) \
  assert property (@(posedge clk) prop) else $display("[%0t] %s", $time, `"name`");
  `ROW(cat, not (a ##1 b))
  `ROW(dly, not (##2 c))
  `ROW(cat3, not (a ##3 b))
  `ROW(chain, not (a ##1 !b ##2 c))
  `ROW(and, not (##2 (c and !b)))
  `ROW(or, not ((b or a) ##3 c))
  `ROW(rng, not (a ##[1:3] b))
  `ROW(rngcat, not (a ##1 !b ##[2:4] b))
  // An impossible match does not pend
  `ROW(within, not ((b ##1 c) within (c ##1 c)))
  `undef ROW
  // A function call fail action runs there
  function automatic int fn();
    $display("[%0t] fn", $time);
    return 0;
  endfunction
  assert property (@(posedge clk) not (a ##1 b))
  else void'(fn());
  // Fail actions a final block cannot run as such, so not run there
  int n;
  task automatic tk();
    n = n + 1;
  endtask
  assert property (@(posedge clk) not (a ##1 b))
  else n <= n + 1;
  assert property (@(posedge clk) not (a ##1 b))
  else
    fork
      n = n + 1;
    join
  assert property (@(posedge clk) not (a ##1 b))
  else tk();
  assert property (@(posedge clk) not (a ##1 b))
  else #1 n = n + 1;
  // A fail action control does not affect the attempts already started (IEEE 1800-2023 20.11)
  initial begin
    if ($test$plusargs("off_at_start")) $assertfailoff;
    #26;
    if ($test$plusargs("off_at_start")) $assertfailon;
    if ($test$plusargs("off_after")) $assertfailoff;
  end
  initial #28 $finish;
endmodule
