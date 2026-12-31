// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The attempts ending on one tick are all decided in the Observed region, before the action of
// any runs in the Reactive region (IEEE 1800-2023 4.4.2.5, 16.14.1), so an $assertkill in one
// action does not stop the others (IEEE 1800-2023 20.11), wherever their assertions are
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  bit clk2 = 0;
  always #5 clk2 = ~clk2;
  int cyc = 0;
  int fails[4];
  int passes[3];
  bit other_kills = 0;

  a_before :
  assert property (@(posedge clk) cyc < 0)
  else ++fails[0];
  Sub u_before (.*);

  // Fails on every tick from the second on
  a_kill :
  assert property (@(posedge clk) 1 |=> 0)
  else if (cyc == 6 && !other_kills) $assertkill;
  // Fails on every tick
  a_kill_one :
  assert property (@(posedge clk) 0)
  else if (cyc == 16 && other_kills) $assertkill;

  a_after :
  assert property (@(posedge clk) cyc < 0) ++passes[0];
  else ++fails[1];
  a_pass :
  assert property (@(posedge clk) disable iff (cyc < 0) cyc >= 0) ++passes[1];
  c_pass :
  cover property (@(posedge clk) cyc >= 0) ++passes[2];
  a_clk2 :
  assert property (@(posedge clk2) cyc < 0)
  else ++fails[2];
  if (1) begin : gen_block
    a_gen :
    assert property (@(posedge clk) cyc < 0)
    else ++fails[3];
  end
  Sub u_after (.*);

  always @(negedge clk) begin
    ++cyc;
    if (cyc == 10) begin
      other_kills = 1;
      $asserton;
    end
    if (cyc == 20) begin
      // Ticks 0 to 6, and 10 to 16
      for (int i = 0; i < 4; ++i) `checkd(fails[i], 14);
      `checkd(u_before.fails, 14);
      `checkd(u_after.fails, 14);
      `checkd(passes[0], 0);
      `checkd(passes[1], 14);
      `checkd(passes[2], 14);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

module Sub (
    input bit clk,
    input int cyc
);
  int fails = 0;
  a_sub :
  assert property (@(posedge clk) cyc < 0)
  else ++fails;
endmodule
