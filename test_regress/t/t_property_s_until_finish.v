// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The tick of a $finish decides the attempts of s_until and s_until_with waiting for it, by the
// values sampled there, also where the simulation ends before they check (IEEE 1800-2023
// 16.12.12, F.5.3)

module t;
  logic clk = 0;
  bit h = 1;
  bit b = 0;

  // The attempts started on the ticks at 5 and 15 pass on the tick at 25
  assert property (@(posedge clk) h s_until b)
  else $display("[%0t] s_until failed", $time);
  assert property (@(posedge clk) h s_until_with b)
  else $display("[%0t] s_until_with failed", $time);

  // Also on an event, as a clock, triggered on that tick
  event ev;
  assert property (@(ev) h s_until b)
  else $display("[%0t] s_until on an event failed", $time);

  initial begin
    repeat (2) begin
      #5 clk = 1;
      ->ev;
      #5 clk = 0;
    end
    #2 b = 1;
    #3 clk = 1;
    ->ev;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
