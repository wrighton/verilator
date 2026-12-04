// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An attempt of s_until that passed on a tick does not fail at the end of simulation, also with
// its pass action still waiting at a $finish (IEEE 1800-2023 16.12.12, F.5.3)

module t;
  logic clk = 0;
  bit h = 1;
  bit b = 0;

  // verilator lint_off ASSERTEOSDLY
  assert property (@(posedge clk) h s_until b) begin
    $display("[%0t] s_until passed", $time);
    #20;
  end
  else $display("[%0t] s_until failed", $time);

  // Nor one that failed on a tick, its fail action still waiting
  bit h2 = 1;
  bit b2 = 0;
  assert property (@(posedge clk) h2 s_until b2)
  else begin
    $display("[%0t] s_until with a waiting fail action failed", $time);
    #20;
  end

  // Nor does one waiting at the end of simulation stop the actions of other attempts there
  bit b3 = 0;
  assert property (@(posedge clk) h s_until b3)
  else begin
    $display("[%0t] s_until with a fail action waiting at the end failed", $time);
    #1;
    $display("[%0t] not reached", $time);
  end
  assert property (@(posedge clk) h s_until b3)
  else $display("[%0t] s_until pending at the end failed", $time);

  // Nor does an s_eventually decided on a tick with its pass action still waiting decide again
  bit q = 0;
  assert property (@(posedge clk) s_eventually q) begin
    $display("[%0t] s_eventually passed", $time);
    #20;
  end
  assert property (@(posedge clk) s_eventually q) begin
    $display("[%0t] other s_eventually passed", $time);
    #20;
  end
  // verilator lint_on ASSERTEOSDLY

  initial begin
    #5 clk = 1;
    #5 clk = 0;
    h2 = 0;
    b = 1;
    q = 1;
    #5 clk = 1;
    #5 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
