// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Shapes of fixed-size arrays of the objects of a rand handle array, by who constrains them
// (the objects, the containing object, its inline constraints, another object reading them as
// state) and how (by element, as a whole), held fixed, dynamic or queue, frozen or free.
// Items reading such an array as a whole are ignored with CONSTRAINTIGN (see
// t_constraint_elem_array_ign_bad); the others are solved.

class Elem;
  rand bit [7:0] v;
  rand bit [7:0] vals[3];
endclass

class Owned;
  rand bit [7:0] vals[3];
  constraint c_own {foreach (vals[i]) vals[i] inside {[8'd10 : 8'd20]};}
endclass

class Fixed;
  rand Elem arr[2];
  rand Owned own[2];
  constraint c {
    foreach (arr[i]) arr[i].v < 8'd100;
    arr[0].vals[1] == arr[0].v;
  }
  function new();
    foreach (arr[i]) arr[i] = new;
    foreach (own[i]) own[i] = new;
  endfunction
endclass

class Dyn;
  rand Elem arr[];
  function new();
    arr = new[2];
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

class Queue;
  rand Elem arr[$];
  function new();
    repeat (2) begin
      automatic Elem e = new;
      arr.push_back(e);
    end
  endfunction
endclass

class Assoc;
  rand Owned arr[int];
  constraint c {arr[5].vals[1] == 8'd12;}
  function new();
    arr[2] = new;
    arr[5] = new;
  endfunction
endclass

// Reads the arrays of a Fixed as state in its inline constraints
class Reader;
  rand int x;
  function int sum_of(Fixed f);
    // verilator lint_off CONSTRAINTIGN
    return randomize() with {x == f.arr[1].vals.sum() with (int'(item));};
    // verilator lint_on CONSTRAINTIGN
  endfunction
endclass

class Captured;
  rand Elem arr[2];
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
  function int run(Reader r);
    // Of this object, read as a whole by the Reader: state, not ignored
    return r.randomize() with {x == arr[0].vals.sum() with (int'(item));};
  endfunction
endclass

module t;
  initial begin
    automatic Fixed f = new;
    automatic Dyn d = new;
    automatic Queue q = new;
    automatic Reader r = new;
    automatic Captured c = new;
    automatic Assoc a = new;
    int randomize_result;
    int changes;
    bit [7:0] last;

    repeat (8) begin
      // Objects' own constraints, and the containing object's by element
      randomize_result = f.randomize();
      `checkd(randomize_result, 1);
      foreach (f.own[i]) foreach (f.own[i].vals[k]) `checkd(f.own[i].vals[k] inside {[10:20]}, 1);
      `checkd(f.arr[0].vals[1], f.arr[0].v);
      if (f.arr[1].vals[2] != last) ++changes;
      last = f.arr[1].vals[2];
      // Inline by element, fixed, dynamic and queue arrays of handles
      randomize_result = f.randomize() with {arr[1].vals[0] == 8'd3;};
      `checkd(randomize_result, 1);
      `checkd(f.arr[1].vals[0], 3);
      randomize_result = d.randomize() with {arr[1].vals[2] == 8'd4;};
      `checkd(randomize_result, 1);
      `checkd(d.arr[1].vals[2], 4);
      randomize_result = q.randomize() with {arr[0].vals[1] == 8'd5;};
      `checkd(randomize_result, 1);
      `checkd(q.arr[0].vals[1], 5);
      // Associative array of handles: the objects', by element, inline by element
      randomize_result = a.randomize() with {arr[2].vals[2] == 8'd15;};
      `checkd(randomize_result, 1);
      foreach (a.arr[k]) foreach (a.arr[k].vals[i]) `checkd(a.arr[k].vals[i] inside {[10:20]}, 1);
      `checkd(a.arr[5].vals[1], 12);
      `checkd(a.arr[2].vals[2], 15);
    end
    // Free arrays: randomized
    `checkd(changes > 3, 1);

    // Inline unique on the array as a whole: solved, with the others
    randomize_result = f.randomize() with {
      unique {arr[1].vals};
      arr[1].vals[0] == 8'd7;
    };
    `checkd(randomize_result, 1);
    `checkd(f.arr[1].vals[0], 7);
    `checkd(f.arr[1].vals[0] != f.arr[1].vals[1] && f.arr[1].vals[0] != f.arr[1].vals[2]
            && f.arr[1].vals[1] != f.arr[1].vals[2], 1);
    // verilator lint_off CONSTRAINTIGN
    // Inline as a whole only: as randomize()
    randomize_result = f.randomize() with {arr[0].vals.sum() with (int'(item)) < 1;};
    `checkd(randomize_result, 1);
    // verilator lint_on CONSTRAINTIGN

    // Read as state by another object: by element and as a whole
    f.arr[1].vals = '{8'd1, 8'd2, 8'd3};
    randomize_result = r.randomize() with {x == int'(f.arr[1].vals[2]);};
    `checkd(randomize_result, 1);
    `checkd(r.x, 3);
    randomize_result = r.sum_of(f);
    `checkd(randomize_result, 1);
    `checkd(r.x, 6);
    c.arr[0].vals = '{8'd4, 8'd5, 8'd6};
    randomize_result = c.run(r);
    `checkd(randomize_result, 1);
    `checkd(r.x, 15);

    // Frozen: kept, read by the solve; contradicted: fails and keeps all
    f.arr[0].vals.rand_mode(0);
    f.arr[0].vals = '{8'd9, 8'd9, 8'd9};
    randomize_result = f.randomize();
    `checkd(randomize_result, 1);
    `checkd(f.arr[0].v, 9);
    `checkd(f.arr[0].vals[0], 9);
    f.arr[0].vals = '{8'd9, 8'd200, 8'd9};
    randomize_result = f.randomize();
    `checkd(randomize_result, 0);
    `checkd(f.arr[0].vals[1], 200);
    randomize_result = f.randomize() with {arr[0].vals[2] == 8'd8;};
    `checkd(randomize_result, 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
