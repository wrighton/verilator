// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill between ticks ends the attempts executing, also one waiting for a goto
// repetition on ticks it does not advance on, and not those starting after it; a runtime
// control turning assertions on again does not undo it (IEEE 1800-2023 20.11)

module t;
  logic clk = 0;
  bit a = 0;
  bit g = 0;
  bit h = 0;
  int ct = 0;
  // Bit n for an action on the tick at 10 * n + 5
  bit [15:0] goto_pass = 0;
  bit [15:0] fails = 0;

  // The attempt of the tick at 5 waits for a second h after the one at 15
  assert property (@(posedge clk) g |-> h [-> 2]) goto_pass[4'($time / 10)] = 1;
  // The attempt of each tick from 55 fails on the next
  assert property (@(posedge clk) a |-> ##1 1'b0)
  else fails[4'($time / 10)] = 1;

  task automatic tick;
    #5 clk = 1;
    #5 clk = 0;
  endtask

  initial begin
    $assertvacuousoff;
    // Ticks at 5, 15, ... 95
    g = 1;
    tick();
    g = 0;
    h = 1;
    tick();
    h = 0;
    // Killed and on again between the ticks at 15 and 25
    #2 $assertkill;
    $asserton;
    #3 clk = 1;
    #5 clk = 0;
    h = 1;
    tick();
    h = 0;
    a = 1;
    tick();
    tick();
    // Killed between the ticks at 55 and 65, on again by a runtime control on the tick at 65
    #2 $assertkill;
    // On, by a value known only at runtime
    ct = 2 + int'(a);
    #3 $assertcontrol(ct);
    clk = 1;
    #5 clk = 0;
    tick();
    tick();
    tick();
    // None, as killed; of the attempts of 45, 65, 75 and 85, failing on 55, 75, 85 and 95
    `checkh(goto_pass, 16'h0);
    `checkh(fails, 16'b1110100000);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
