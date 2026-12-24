// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Writes through an array of virtual interfaces that is only assigned in an initial, in a design
// without class objects

interface Ifc;
  int a = 0;
endinterface

module t;

  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  int sel;
  assign sel = cyc % 2;

  Ifc ifcs[2] ();
  virtual Ifc vifs[2];
  initial begin
    vifs[0] = ifcs[0];
    vifs[1] = ifcs[1];
  end
  always @(posedge clk) vifs[sel].a = cyc;

  always @(negedge clk) begin
    if (cyc == 5) begin
      `checkd(ifcs[0].a, 4);
      `checkd(ifcs[1].a, 3);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
