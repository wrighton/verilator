// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill only a task an action of a concurrent assertion calls calls runs in the Reactive
// region (IEEE 1800-2023 4.4), so ends the attempt of its tick (IEEE 1800-2023 20.11), while,
// called between ticks by another process, it ends those executing then, not the one of the next
// tick; a sequence event control, not an assertion, is not ended by it

module t;
  logic clk = 0;
  int n = 0;
  int fails = 0;
  task automatic zap;
    $assertkill;
    $asserton;
  endtask

  task automatic wrap;
    zap();
  endtask

  assert property (@(posedge clk) n != 1)
  else zap();
  // Deciding on the tick of that kill, which the action does not end, so failing
  int decided_fails = 0;
  assert property (@(posedge clk) n == 2 |=> 1'b0)
  else ++decided_fails;
  // Also by a task a task an action calls calls
  assert property (@(posedge clk) n != 3)
  else wrap();
  // Fails on the second tick, unless killed
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++fails;

  assert property (@(posedge clk) n == 3 |=> 1'b0)
  else ++fails;
  // Starts on the tick after a kill between ticks, so fails on the next
  int late_fails = 0;
  assert property (@(posedge clk) n == 5 |=> 1'b0)
  else ++late_fails;
  initial #42 zap();

  // Starts on the tick of the kill, and matches on the next
  int seq_hits = 0;
  sequence s;
    @(posedge clk) n == 1 ##1 n == 2;
  endsequence
  initial forever begin
    @(s);
    ++seq_hits;
  end

  initial begin
    for (n = 1; n <= 6; ++n) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(fails, 0);
    `checkd(seq_hits, 1);
    `checkd(late_fails, 1);
    `checkd(decided_fails, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
