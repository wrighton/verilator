// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Fixed-size array members of the objects of a rand handle array that the containing object's
// constraints read through a member object holding the array of handles, or a member object of
// the objects, are solved with the objects, as the members' rand_mode allows; a failed call
// leaves every object as it was (see t_randomize_elem_array_grid for a multi-dimensional array
// of handles)

class Elem;
  rand bit [7:0] v;
  rand bit [7:0] w;
  rand bit [7:0] vals[3];
endclass

// Of an array of handles of a member object
class Inner;
  rand Elem arr[2];
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

class Outer;
  rand Inner m;
  constraint c {foreach (m.arr[i]) m.arr[i].vals[1] == 8'(i + 20);}
  function new();
    m = new;
  endfunction
endclass

// Of member objects of the objects
class Sub;
  rand bit [6:0] vals[2:4];
endclass

class SubElem;
  rand bit [7:0] v;
  rand Sub s;
  function new();
    s = new;
  endfunction
endclass

class SubHolder;
  rand SubElem a[2];
  constraint c {foreach (a[i]) a[i].s.vals[3] == 7'(i + 40);}
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Outer o = new;
    automatic SubHolder sh = new;
    int randomize_result;
    bit [7:0] kept_vals[3];

    randomize_result = o.randomize();
    `checkd(randomize_result, 1);
    `checkd(o.m.arr[0].vals[1], 20);
    `checkd(o.m.arr[1].vals[1], 21);
    o.m.arr[1].vals.rand_mode(0);
    o.m.arr[1].vals[1] = 8'd3;
    kept_vals = o.m.arr[0].vals;
    randomize_result = o.randomize();
    `checkd(randomize_result, 0);
    `checkd(o.m.arr[1].vals[1], 3);
    `checkd(o.m.arr[0].vals == kept_vals, 1);

    randomize_result = sh.randomize();
    `checkd(randomize_result, 1);
    `checkd(sh.a[0].s.vals[3], 40);
    `checkd(sh.a[1].s.vals[3], 41);
    sh.a[0].s.vals.rand_mode(0);
    sh.a[0].s.vals[3] = 7'd2;
    randomize_result = sh.randomize();
    `checkd(randomize_result, 0);
    `checkd(sh.a[0].s.vals[3], 2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
