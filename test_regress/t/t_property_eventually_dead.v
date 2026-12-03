// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An s_eventually whose outcome the property does not depend on: under a property if of 0, which
// passes each attempt vacuously (IEEE 1800-2023 16.12.14), and in an 'and' with a constant 0
// under a 'not', which passes each attempt on its first tick. Not checked: an accept_on of 1 over
// it, whose pass action runs more than once for each attempt. Also where its context does not
// use its outcome.
module t (
    input clk
);
  int cyc = 0;
  logic b = 0, r = 0;
  int ticks = 0;
  int passes[3];
  localparam bit EN = 0;
  logic c = 0;
  int fails[3];
  int dpasses[3];
  int lpasses = 0;
  // An antecedent with a match item, not folded, also with an s_eventually in the consequent
  property p_local;
    int v;
    (1'b1, v = cyc) |=> (cyc == v + 1);
  endproperty
  always @(posedge clk) begin
    cyc <= cyc + 1;
    ++ticks;
  end
  assert property (@(posedge clk) if (1'b0) sync_reject_on (r) (s_eventually b))++passes[0];
  else `stop;
  assert property (@(posedge clk) not ((s_eventually b) and 1'b0))++passes[1];
  else `stop;
  // So also a cover with a pass statement, which is kept without coverage, runs it on each
  // attempt (IEEE 1800-2023 16.14.3)
  cover property (@(posedge clk) not ((s_eventually b) and 1'b0))++passes[2];
  // Also where each attempt is disabled, which neither passes nor fails (IEEE 1800-2023
  // 16.12.1), and in the consequent of an implication whose antecedent never matches, which
  // passes each attempt vacuously once the antecedent cannot match (16.12.7)
  assert property (@(posedge clk) disable iff (!EN) (s_eventually b) and (s_eventually c))
    ++dpasses[0];
  else ++fails[0];
  assert property (@(posedge clk) 1'b0 |-> (s_eventually b) and (s_eventually c))++dpasses[1];
  else ++fails[1];
  assert property (@(posedge clk) 1'b1 ##1 EN |=> (s_eventually b) and (s_eventually c))
    ++dpasses[2];
  else ++fails[2];
  assert property (@(posedge clk) p_local)++lpasses;
  else `stop;
  always @(negedge clk) begin
    if (cyc == 10) begin
      `checkd(passes[0], ticks);
      `checkd(passes[1], ticks);
      `checkd(passes[2], ticks);
      `checkd(dpasses[0], 0);
      `checkd(dpasses[1], ticks);
      `checkd(dpasses[2], ticks - 1);
      foreach (fails[i]) `checkd(fails[i], 0);
      `checkd(lpasses, ticks - 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
