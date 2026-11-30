// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The attempt from 5 of each property is pending at the end of simulation, as b holds and d
// does not fall: a negated weak until, which is strong, and a strong until under a property if
// fail there, a negated strong until and a weak until under a property if/else do not (IEEE
// 1800-2023 16.12.3, 16.12.8, 16.12.12)

module t (
    input clk
);
  int cyc = 0;
  wire a = 1'b1;
  wire b = cyc >= 5;
  wire c = cyc == 5;
  wire d = cyc >= 5;

  assert property (@(posedge clk) c |-> not (b until !d))
  else $display("[%0t] negated until failed", $time);
  assert property (@(posedge clk) c |-> not (b s_until !d))
  else $display("[%0t] negated s_until failed", $time);
  assert property (@(posedge clk) c |-> if (a) (b s_until !d))
  else $display("[%0t] if s_until failed", $time);
  assert property (@(posedge clk) c |-> if (a) (b until_with !d))
  else $display("[%0t] if until_with failed", $time);
  assert property (@(posedge clk) c |-> if (a) (b until !d) else d)
  else $display("[%0t] if else until failed", $time);

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
