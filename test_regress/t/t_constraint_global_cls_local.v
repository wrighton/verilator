// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Test: global constraints on the members of the objects of arrays of handles, with the classes
// declared in a module
module t;
  class Slot;
    rand bit [6:0] value;
  endclass

  class Bag;
    rand Slot slots[0:3];
    constraint c {slots[2].value == 7'd19;}
    function new;
      foreach (slots[i]) slots[i] = new;
    endfunction
  endclass

  class Owner;
    rand Bag b;
    rand bit [6:0] z;
    constraint c {
      z == 7'd77;
      b.slots[0].value == 7'd91;
    }
    function new;
      b = new;
    endfunction
  endclass

  initial begin
    automatic Owner o = new;
    automatic int randomize_result;
    repeat (10) begin
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkd(o.z, 77);
      `checkd(o.b.slots[0].value, 91);
      `checkd(o.b.slots[2].value, 19);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
