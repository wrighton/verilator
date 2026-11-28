// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// At $finish an attempt still pending gets the verdict of the neutral reading of the finite
// run (IEEE 1800-2023 F.5.3): a weak until holds, so its negation fails. Attempts 0 to 10
// below, the last on the tick of $finish; each line of the output is one attempt failing at
// the end of simulation.

module t;
  logic clk = 1'b0;
  int cyc = 0;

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

  // Under an implication: attempts 0, 3, 6 and 9 pending, reported once for now
  assert property (@(posedge clk) (cyc % 3 == 0) |-> not (1'b1 until (cyc == 100)))
  else if (cyc > 10) $display("EOS_IMPLIED_NOT_UNTIL");
  assert property (@(posedge clk) (cyc % 3 == 0) |=> not (1'b1 until (cyc == 100)))
  else if (cyc > 10) $display("EOS_NEXT_NOT_UNTIL");
  assert property (@(posedge clk) (cyc % 3 == 0) |-> not (1'b1 until_with (cyc == 100)))
  else if (cyc > 10) $display("EOS_IMPLIED_NOT_UNTIL_WITH");

  // Holding at the end, so no line
  assert property (@(posedge clk) 1'b1 until (cyc == 100))
  else if (cyc > 10) $display("EOS_UNTIL");
  assert property (@(posedge clk) not (not (1'b1 until (cyc == 100))))
  else if (cyc > 10) $display("EOS_NOT_NOT_UNTIL");
  assert property (@(posedge clk) (cyc % 3 == 0) |-> not (not (1'b1 until (cyc == 100))))
  else if (cyc > 10) $display("EOS_IMPLIED_NOT_NOT_UNTIL");
endmodule
