// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Events of a type declared in a procedural block and in a task
module t;
  int n = 0;
  task automatic fire_typed();
    typedef event ev_t;
    ev_t e;
    int k;
    // The other variables are still reset on each call
    `checkd(k, 0);
    k = 5;
    ->e;
    if (e.triggered) n += 1;
  endtask

  // With no other variable to reset
  task automatic fire_typed_only();
    typedef event ev_only_t;
    ev_only_t e;
    ->e;
    if (e.triggered) n += 1;
  endtask

  initial begin
    typedef event event_t;
    event_t ev;
    ->ev;
    `checkd(ev.triggered, 1);
    #1;
    `checkd(ev.triggered, 0);
    repeat (2) begin
      fire_typed();
      fire_typed_only();
    end
    `checkd(n, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
