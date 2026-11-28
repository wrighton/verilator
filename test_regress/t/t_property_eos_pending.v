// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// At $finish an attempt still pending gets the verdict of the neutral reading of the finite
// run (IEEE 1800-2023 F.5.3): a weak until holds, so its negation fails, a followed-by whose
// antecedent has not matched fails, and an implication into the next tick holds vacuously, so
// its negation fails. Attempts 0 to 10 below, the last on the tick of $finish; each line of
// the output is one attempt failing at the end of simulation.

module t;
  logic clk = 1'b0;
  int cyc = 0;
  int n_nba = 0;

  initial forever #5 clk = ~clk;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Every attempt pending, so failing at the end
  assert property (@(posedge clk) not (1'b1 until (cyc == 100)))
  else if (cyc > 10) $display("EOS_NOT_UNTIL");
  assert property (@(posedge clk) not (1'b1 until_with (cyc == 100)))
  else if (cyc > 10) $display("EOS_NOT_UNTIL_WITH");
  // Attempts 0 to 5 are cancelled by the disable on tick 5
  assert property (@(posedge clk) disable iff (cyc == 5) not (1'b1 until (cyc == 100)))
  else if (cyc > 10) $display("EOS_DISABLED_NOT_UNTIL");

  // Under an implication: attempts 0, 3, 6 and 9 pending
  assert property (@(posedge clk) (cyc % 3 == 0) |-> not (1'b1 until (cyc == 100)))
  else if (cyc > 10) $display("EOS_IMPLIED_NOT_UNTIL");
  assert property (@(posedge clk) (cyc % 3 == 0) |=> not (1'b1 until (cyc == 100)))
  else if (cyc > 10) $display("EOS_NEXT_NOT_UNTIL");
  assert property (@(posedge clk) (cyc % 3 == 0) |-> not (1'b1 until_with (cyc == 100)))
  else if (cyc > 10) $display("EOS_IMPLIED_NOT_UNTIL_WITH");

  // Attempt 10 pending, the others decided during the simulation
  assert property (@(posedge clk) (cyc == 10) #=# 1'b1)
  else if (cyc > 10) $display("EOS_FOLLOWED_BY");
  assert property (@(posedge clk) not ((cyc == 10) |=> 1'b0))
  else if (cyc > 10) $display("EOS_NOT_IMPLICATION");
  assert property (@(posedge clk) (cyc >= 0) |-> not ((cyc == 10) |=> 1'b0))
  else if (cyc > 10) $display("EOS_NESTED_NOT_IMPLICATION");

  // Holding at the end, so no line: an attempt holding there runs no action
  assert property (@(posedge clk) not (1'b1 s_until (cyc == 100))) $display("EOS_NOT_S_UNTIL");
  else $display("EOS_NOT_S_UNTIL_FAIL");
  assert property (@(posedge clk) not (s_always [0:20] 1'b1)) $display("EOS_NOT_S_ALWAYS");
  else $display("EOS_NOT_S_ALWAYS_FAIL");
  assert property (@(posedge clk) 1'b1 until (cyc == 100))
  else if (cyc > 10) $display("EOS_UNTIL");
  assert property (@(posedge clk) not (not (1'b1 until (cyc == 100))))
  else if (cyc > 10) $display("EOS_NOT_NOT_UNTIL");
  assert property (@(posedge clk) (cyc % 3 == 0) |-> not (not (1'b1 until (cyc == 100))))
  else if (cyc > 10) $display("EOS_IMPLIED_NOT_NOT_UNTIL");
  assert property (@(posedge clk) (cyc == 10) |=> 1'b0)
  else if (cyc > 10) $display("EOS_IMPLICATION");
  // A negated consequent does not negate the implication
  assert property (@(posedge clk) (cyc == 10) |=> !(cyc >= 0))
  else if (cyc > 10) $display("EOS_IMPLICATION_NOT_CONSEQUENT");
  assert property (@(posedge clk) not ((cyc == 10) #=# 1'b1))
  else if (cyc > 10) $display("EOS_NOT_FOLLOWED_BY");
  // The negation of a weak sequence pending holds, a deliberate departure from F.5.3
  assert property (@(posedge clk) not ((cyc == 10) ##1 1'b1))
  else if (cyc > 10) $display("EOS_NOT_SEQUENCE");
  // A nonblocking assignment in the action run at the end runs as a blocking one
  assert property (@(posedge clk) (cyc == 10) #=# 1'b1)
  else n_nba <= n_nba + 1;

endmodule
