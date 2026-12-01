// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints on members of the member objects of the elements of a handle array, whose
// class has a variable with rand_mode() used

class Item;
  rand bit [6:0] v;
  rand bit [14:0] u;
endclass

class Wrap;
  rand Item c;
  function new();
    c = new;
  endfunction
endclass

class WrapArr;
  rand Wrap ws[3];
  constraint c_ws {
    foreach (ws[i]) ws[i].c.v inside {[7'h10 : 7'h20]};
    ws[1].c.u == 15'h7;
  }
  function new();
    foreach (ws[i]) ws[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic WrapArr wa = new;
    automatic Item it = new;
    automatic int randomize_result;
    it.v = 7'h55;
    it.v.rand_mode(0);
    repeat (5) begin
      randomize_result = it.randomize();
      `checkd(randomize_result, 1);
      `checkd(it.v, 7'h55);
      randomize_result = wa.randomize();
      `checkd(randomize_result, 1);
      foreach (wa.ws[i]) `checkd(wa.ws[i].c.v inside {[7'h10 : 7'h20]}, 1'b1);
      `checkd(wa.ws[1].c.u, 15'h7);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
