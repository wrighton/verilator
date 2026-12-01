// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The size of a rand array of an object an inline constraint reads but does not randomize, as
// of a handle of the caller, is a state value (IEEE 1800-2023 18.7); of a rand member object,
// it is solved

class Other;
  rand bit [7:0] arr[];
endclass

class Plain;
  rand bit [7:0] x;
endclass

class WithMember;
  rand Other o;
  rand bit [7:0] x;
  function new;
    o = new;
  endfunction
endclass

module t;
  initial begin
    automatic Plain p = new;
    automatic WithMember m = new;
    automatic Other o = new;
    automatic Other on = null;
    int ok;

    o.arr = new[3];
    ok = p.randomize() with {x == 8'(o.arr.size());};
    `checkd(ok, 1);
    `checkd(p.x, 3);
    `checkd(o.arr.size(), 3);
    ok = p.randomize() with {o.arr.size() == 5;};
    `checkd(ok, 0);
    `checkd(o.arr.size(), 3);
    ok = p.randomize() with {
      on != null -> x == 8'(on.arr.size());
      x == 9;
    };
    `checkd(ok, 1);
    `checkd(p.x, 9);

    m.o.arr = new[2];
    ok = m.randomize() with {o.arr.size() == 4;};
    `checkd(ok, 1);
    `checkd(m.o.arr.size(), 4);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
