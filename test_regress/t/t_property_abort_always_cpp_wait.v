// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0


// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  import "DPI-C" context function void control(input int controlType);

  bit clk, a, b, e = 1;
  int passes = 0, fails = 0;

  // The attempts of a wait matching on one tick are held together, also where the pass action
  // was off at the start of only one of them: those of the first two ticks pass with it off,
  // and those of the next three are accepted with it on
  assert property (@(posedge clk) sync_accept_on (b) (a [-> 1] |-> always[0: 2] e)) passes += 1;
  else fails += 1;

  initial begin
    for (int tick = 0; tick < 7; ++tick) begin
      if (tick == 0) control(7);  // PassOff
      if (tick == 2) control(6);  // PassOn
      #1 b = tick == 4;
      a = tick % 2 == 1;
      #1 clk = 1;
      #1 clk = 0;
    end
    `checkd(passes, 3);
    `checkd(fails, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
