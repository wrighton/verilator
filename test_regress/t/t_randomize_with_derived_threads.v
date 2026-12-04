// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Sized;
  rand bit [3:0] ba[];
  rand bit [7:0] a;
endclass

// Relating the size of its own array to one the with clause sizes
class SizedRel extends Sized;
  rand bit [3:0] dd[];
  constraint c_dd {dd.size() == ba.size() + 1;}
endclass

module t;
  logic clk = 0;
  int cyc = 0;
  SizedRel sr1 = new;
  SizedRel sr2 = new;
  Sized sz1 = sr1;
  Sized sz2 = sr2;

  initial forever #5 clk = ~clk;

  // Objects randomized through a handle of the class in processes the threads may run at once
  always @(posedge clk) begin
    automatic int ok = sz1.randomize() with {
      ba.size() == 2;
      a == 8'(cyc);
    };
    `checkd(ok, 1);
    `checkd(sr1.a, 8'(cyc));
    `checkd(sr1.ba.size(), 2);
    `checkd(sr1.dd.size(), 3);
  end
  always @(posedge clk) begin
    automatic int ok = sz2.randomize() with {
      ba.size() == 3;
      a == 8'(cyc + 100);
    };
    `checkd(ok, 1);
    `checkd(sr2.a, 8'(cyc + 100));
    `checkd(sr2.ba.size(), 3);
    `checkd(sr2.dd.size(), 4);
  end
  always @(posedge clk) begin
    ++cyc;
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
