// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill an action of a concurrent assertion calls, also by a task, runs in the
// Reactive region (IEEE 1800-2023 4.4), so ends the attempts executing then, also those of its
// tick, and one an immediate assertion's action calls before a tick, or another procedure
// does between ticks, ends those executing then, not the one of the tick; a later control does
// not undo an earlier kill (IEEE 1800-2023 20.11). Each phase runs on its own ticks, where the
// attempt of its first tick, failing on the next, counts unless a kill ends it.

module t;
  logic clk = 0;
  int ph = 0;
  int n = 0;
  int fails[9];
  int cmd = 0;
  task automatic zap;
    $assertkill;
    $asserton;
  endtask

  // Phase 1: killed by a task an action calls on the first tick
  assert property (@(posedge clk) !(ph == 1 && n == 1))
  else zap();
  // Phase 3: killed between the ticks, then by an action on the second tick
  assert property (@(posedge clk) !(ph == 3 && n == 2))
  else begin
    $assertkill;
    $asserton;
  end
  // Phase 4: killed between the ticks, then an action kills only assumptions
  assert property (@(posedge clk) !(ph == 4 && n == 2))
  else $assertcontrol(5, 1, 4);
  // Phase 5: killed between the ticks, then an action turns assertions on, by a runtime value
  assert property (@(posedge clk) !(ph == 5 && n == 2))
  else $assertcontrol(cmd);

  // Phase 8: two actions kill on the second tick, after the attempt of the first decides there
  assert property (@(posedge clk) !(ph == 8 && n == 2))
  else begin
    $assertkill;
    $asserton;
  end
  assert property (@(posedge clk) !(ph == 8 && n == 2))
  else begin
    $assertkill;
    $asserton;
  end
  // The attempt of the first tick of each phase fails on its second, evaluated after the
  // actions above, as Verilator orders them
  assert property (@(posedge clk) ph != 0 && n == 1 |=> 1'b0)
  else ++fails[ph];
  // Phase 7: an action kills, then ends the simulation, before the end of a strong obligation
  // of the first tick, which so does not fail there
  assert property (@(posedge clk) ph == 7 && n == 1 |-> s_always [1:4] 1'b1)
  else $display("EOS_KILLED_BAD");
  assert property (@(posedge clk) !(ph == 7 && n == 2))
  else begin
    $assertkill;
    $asserton;
    $write("*-* All Finished *-*\n");
    $finish;
  end

  task automatic tick;
    #5 clk = 1;
    #5 clk = 0;
  endtask
  task automatic phase(int p);
    ph = p;
    n = 1;
    tick();
    n = 2;
    if (p >= 3 && p <= 5) begin
      #2 $assertkill;
      $asserton;
      #3 clk = 1;
      #5 clk = 0;
    end
    else begin
      if (p == 2) begin
        #5;
        // Killed by an immediate assertion's action, before the second tick
        assert (0)
        else begin
          $assertkill;
          $asserton;
        end
        clk = 1;
        #5 clk = 0;
      end
      else tick();
    end
    n = 0;
    ph = 0;
    tick();
  endtask

  initial begin
    $assertvacuousoff;
    cmd = 2 + n + 1;
    // Phase 6: not killed, so failing
    phase(6);
    phase(1);
    phase(2);
    phase(3);
    phase(4);
    phase(5);
    phase(8);
    `checkd(fails[6], 1);
    `checkd(fails[1], 0);
    `checkd(fails[2], 0);
    `checkd(fails[3], 0);
    `checkd(fails[4], 0);
    `checkd(fails[5], 0);
    `checkd(fails[8], 1);
    phase(7);
  end
endmodule
