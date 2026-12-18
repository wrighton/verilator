// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The vacuous passes of an assertion run its pass action, also one that may kill; an $assertkill
// an action calls ends the attempts of its tick (IEEE 1800-2023 20.11)

module t;
  logic clk = 0;
  int n = 0;
  int fails = 0;
  int vacuous = 0;
  function automatic bit holds;
    return 1'b1;
  endfunction

  assert property (@(posedge clk) n != 2)
  else begin
    $assertkill;
    $asserton;
  end
  // Fails on the tick after its start at the kill, unless the kill ends it
  assert property (@(posedge clk) n == 2 |=> 1'b0)
  else ++fails;
  // Vacuous on each tick but that of the kill, whose attempt the kill ends
  assert property (@(posedge clk) n == 2 |-> ##1 holds())
  begin
    ++vacuous;
    if (n == 99) $assertkill;
  end

  initial begin
    for (n = 1; n <= 4; ++n) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(fails, 0);
    `checkd(vacuous, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
