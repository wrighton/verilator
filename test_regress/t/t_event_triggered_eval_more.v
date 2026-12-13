// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  event e;
endclass

module t (
    input clk,
    input poke,
    input [7:0] val,
    output logic [7:0] q,
    output logic combSeen
);

  event e;
  Cls c = new;
  int cyc = 0;
  int waited = 0;

  clocking cb @(posedge clk);
    output q;
  endclocking

  initial q = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    ->>e;
    ->c.e;
    if (cyc == 6) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  assign combSeen = poke && e.triggered;

  // Later evaluation in the time step of the clock edge
  always @(posedge poke) begin
    `checkd(e.triggered, 1);
    `checkd(c.e.triggered, 1);
    cb.q <= val;
  end

  always @(posedge poke) begin
    wait (e.triggered);
    waited = waited + 1;
  end

  // Later time step
  always @(negedge poke) begin
    `checkd(e.triggered, 0);
    `checkd(c.e.triggered, 0);
    `checkd(waited, cyc);
  end

endmodule
