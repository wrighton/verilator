// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk,
    input poke
);

  event e;
  // verilator tracing_off
  event hostEvent;
  event late;
  // verilator tracing_on
  int cyc = 0;
  int resumed = 0;
  bit fired = 0;

  default clocking @(posedge clk);
  endclocking

  always @(posedge clk) begin
    `checkd(resumed, cyc);
    `checkd(hostEvent.triggered, 1);
    cyc <= cyc + 1;
    fired = cyc % 3 == 1;
    if (cyc == 7) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Also runs in the later evaluation, where the trace must not show the event again
  always @(posedge clk or posedge poke) if (!poke && cyc % 3 == 1) ->e;

  // Raised by a later evaluation in the time step of the clock edge
  always @(posedge poke) `checkd(e.triggered, fired);

  // The clock edge was in this time step, so this does not wait for the next one
  always @(posedge poke) begin
    ##0;
    resumed = resumed + 1;
  end

  always @(posedge poke) ->late;

  // Lowered in a later time step
  always @(negedge poke) begin
    `checkd(e.triggered, 0);
    `checkd(late.triggered, 0);
    `checkd(hostEvent.triggered, 0);
  end

  // Called by the host, before the first evaluation in a time step
  export "DPI-C" function fireHostEvent;
  function void fireHostEvent();
    `checkd(e.triggered, 0);
    `checkd(hostEvent.triggered, 0);
    ->hostEvent;
    `checkd(hostEvent.triggered, 1);
  endfunction

  // Runs in a later time step than the last evaluation, which triggered it
  final `checkd(late.triggered, 0);

endmodule
