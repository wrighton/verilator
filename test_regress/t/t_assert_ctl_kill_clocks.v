// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill an action of a concurrent assertion calls runs in the Reactive region (IEEE
// 1800-2023 4.4), so ends the attempts of another clock ticking later in its time step on that
// tick, also the one deciding there, while one starting there proceeds (IEEE 1800-2023 20.11);
// and vacuous passes still run their action in a design with an action that may kill.

module t;
  logic ca = 0, cb = 0, go = 0;
  int n = 0;
  int fails = 0;
  int passes = 0;
  int vacuous = 0;
  function automatic bit holds;
    return 1'b1;
  endfunction

  // Kills on the tick of ca at 15, and ticks cb in that time step
  assert property (@(posedge ca) 1'b0)
  else begin
    $assertkill;
    $asserton;
    go = 1;
  end
  // The attempt of the cb tick at 5 decides on the cb tick at 15, after the kill, so ends
  assert property (@(posedge cb) n == 1 |=> 1'b0)
  else ++fails;
  // The attempt starting on that tick passes on the next, at 25, as do the vacuous ones of 25 and
  // 35
  assert property (@(posedge cb) n == 2 |=> 1'b1) if (n == 3) ++passes;
  // Vacuous on each cb tick but one, with an action that may kill
  assert property (@(posedge cb) n == 2 |-> ##1 holds())
  begin
    ++vacuous;
    if (n == 99) $assertkill;
  end
  always @(posedge go) cb = 1;

  initial begin
    n = 1;
    #5 cb = 1;
    #5 begin
      cb = 0;
      n = 2;
    end
    #5 ca = 1;
    #5 begin
      ca = 0;
      cb = 0;
      n = 3;
    end
    #5 cb = 1;
    #5 cb = 0;
    #5 cb = 1;
    #5 cb = 0;
    `checkd(fails, 0);
    `checkd(passes, 3);
    // Ticks at 5, 15, 25 and 35: vacuous on all but 15, whose attempt passes on 25
    `checkd(vacuous, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
