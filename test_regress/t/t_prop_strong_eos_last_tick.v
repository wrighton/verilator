// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// With a on the last tick only: an s_nexttime, or the consequent of a followed-by, to start on
// the tick after it fails at the end of simulation, as that tick does not exist (IEEE 1800-2023
// 16.12.9, 16.12.10); while a |=> p is (a ##1 1) |-> p, whose antecedent does not match there,
// so no obligation starts and none fails, also of a strong p (16.12.7)

module t (
    input clk
);

  int cyc = 0;
  bit a = 0;
  bit b = 0;
  bit d = 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    // a and b hold, as sampled, on the last tick only
    a <= (cyc == 9);
    b <= (cyc == 8);
    if (cyc == 10) begin
      $display("*-* All Finished *-*");
      $finish;
    end
  end

  s_nexttime_row: assert property (@(posedge clk) a |-> s_nexttime d)
  else $display("EOS s_nexttime");
  s_nexttime_top_row: assert property (@(posedge clk) s_nexttime d)
  else $display("EOS s_nexttime top");
  followed_by_row: assert property (@(posedge clk) a |-> (1'b1 #=# d))
  else $display("EOS followed-by");
  // Each pair alike
  s_always_row: assert property (@(posedge clk) a |=> s_always[0:2] d)
  else $display("EOS s_always");
  s_always_seq_row: assert property (@(posedge clk) (a ##1 1'b1) |-> s_always[0:2] d)
  else $display("EOS s_always seq");
  s_eventually_row: assert property (@(posedge clk) a |=> s_eventually d)
  else $display("EOS s_eventually");
  s_eventually_seq_row: assert property (@(posedge clk) (a ##1 1'b1) |-> s_eventually d)
  else $display("EOS s_eventually seq");
  s_until_row: assert property (@(posedge clk) a |=> (d s_until !d))
  else $display("EOS s_until");
  groups_row: assert property (@(posedge clk) (b ##[1:2] a) |=> s_always[0:1] d)
  else $display("EOS groups");
  nexttime_row: assert property (@(posedge clk) a |-> nexttime d)
  else $display("EOS weak nexttime");

endmodule
