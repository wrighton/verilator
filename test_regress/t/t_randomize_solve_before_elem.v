// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An element solved before the variable it controls takes either value about half the time
// (IEEE 1800-2023 18.5.10); solved together, it is 1 only when x is 0
class ElemFixed;
  rand bit a[2];
  rand bit [7:0] x;
  constraint c {
    a[0] -> x == 0;
    solve a[0] before x;
  }
endclass

class ElemDyn;
  rand bit a[];
  rand bit [7:0] x;
  constraint c {
    a[1] -> x == 0;
    solve a[1] before x;
  }
  function new();
    a = new[2];
  endfunction
endclass

class ElemQueue;
  rand bit a[$];
  rand bit [7:0] x;
  constraint c {
    a[1] -> x == 0;
    solve a[1] before x;
  }
  function new();
    a = '{0, 0};
  endfunction
endclass

class ElemAssoc;
  rand bit a[int];
  rand bit [7:0] x;
  constraint c {
    a[5] -> x == 0;
    solve a[5] before x;
  }
  function new();
    a[5] = 0;
  endfunction
endclass

class Elem2D;
  rand bit a[2][3];
  rand bit [7:0] x;
  constraint c {
    a[1][2] -> x == 0;
    solve a[1][2] before x;
  }
endclass

class Sub;
  rand bit [7:0] y;
endclass

// A member of an object of an array of objects: of this object's array, of a member object's,
// and a member of a member object of such an object
class ObjField;
  rand bit [7:0] value;
endclass

class ObjReg;
  rand ObjField f;
  rand bit w;
  function new();
    f = new;
  endfunction
endclass

class ObjBlock;
  rand ObjReg regs[4];
  function new();
    foreach (regs[i]) regs[i] = new;
  endfunction
endclass

class ElemObj;
  rand ObjReg o[2];
  rand ObjReg d[];
  rand ObjBlock b;
  rand bit s;
  rand bit t;
  rand bit [7:0] x;
  constraint c {
    o[1].w -> x == 0;
    solve o[1].w before x;
    foreach (b.regs[i]) {
      s -> b.regs[i].f.value == 0;
      solve s before b.regs[i].f.value;
    }
    foreach (d[i]) {
      t -> d[i].f.value == 0;
      solve t before d[i].f.value;
    }
  }
  function new();
    foreach (o[i]) o[i] = new;
    d = new[3];
    foreach (d[i]) d[i] = new;
    b = new;
  endfunction
endclass

// Bits of members of member objects of objects of an array, each set by an element of a
// two-dimensional array solved before it
class ElemObjBits;
  rand ObjBlock b;
  rand bit [3:0] help[2][8];
  constraint c {
    foreach (b.regs[i]) {
      foreach (help[i/2][p]) {
        solve help[i/2][p] before b.regs[i].f.value;
        if (help[i/2][p] == 4'(i % 2)) {
          b.regs[i].f.value[p] == 1'b1;
        } else {
          b.regs[i].f.value[p] == 1'b0;
        }
      }
    }
  }
  function new();
    b = new;
  endfunction
endclass

// Elements the ordering cannot name: of an empty queue, by a 64-bit key, a subarray, and a
// member of an object in no constraint
class ElemIgnored;
  rand Sub s;
  rand bit e[$];
  rand bit aa[longint];
  rand bit m[2][3];
  rand bit [7:0] x;
  constraint c {
    foreach (e[i]) e[i] -> x == 0;
    aa[5] -> x == 0;
    m[1][2] -> x == 0;
    solve e[0] before x;
    solve aa[5] before x;
    solve m[1] before x;
    solve s.y before x;
  }
  function new();
    s = new;
    aa[5] = 0;
  endfunction
endclass

module t;
  initial begin
    automatic ElemFixed ef = new;
    automatic ElemDyn ed = new;
    automatic ElemQueue eq = new;
    automatic ElemAssoc ea = new;
    automatic Elem2D e2 = new;
    automatic ElemIgnored ei = new;
    automatic ElemObj eo = new;
    automatic ElemObjBits eb = new;
    automatic int n_fixed = 0;
    automatic int n_dyn = 0;
    automatic int n_queue = 0;
    automatic int n_assoc = 0;
    automatic int n_2d = 0;
    automatic int n_obj = 0;
    automatic int n_member = 0;
    automatic int n_dynobj = 0;
    int randomize_result;
    repeat (200) begin
      randomize_result = ef.randomize();
      `checkd(randomize_result, 1);
      n_fixed += ef.a[0];
      randomize_result = ed.randomize();
      `checkd(randomize_result, 1);
      n_dyn += ed.a[1];
      randomize_result = eq.randomize();
      `checkd(randomize_result, 1);
      n_queue += eq.a[1];
      randomize_result = ea.randomize();
      `checkd(randomize_result, 1);
      n_assoc += ea.a[5];
      randomize_result = e2.randomize();
      `checkd(randomize_result, 1);
      n_2d += e2.a[1][2];
      randomize_result = eo.randomize();
      `checkd(randomize_result, 1);
      n_obj += eo.o[1].w;
      n_member += eo.s;
      n_dynobj += eo.t;
      randomize_result = eb.randomize();
      `checkd(randomize_result, 1);
      foreach (eb.b.regs[i]) begin
        for (int p = 0; p < 8; ++p) begin
          `checkd(eb.b.regs[i].f.value[p], eb.help[i/2][p] == 4'(i % 2));
        end
      end
    end
    if (n_fixed < 50 || n_dyn < 50 || n_queue < 50 || n_assoc < 50 || n_2d < 50) begin
      $write("%%Error: element 1 in %0d, %0d, %0d, %0d, %0d of 200\n", n_fixed, n_dyn, n_queue,
             n_assoc, n_2d);
      `stop;
    end
    if (n_obj < 50 || n_member < 50 || n_dynobj < 50) begin
      $write("%%Error: object member 1 in %0d, %0d, %0d of 200\n", n_obj, n_member, n_dynobj);
      `stop;
    end
    // Ordering on elements it cannot name has no effect
    randomize_result = ei.randomize();
    `checkd(randomize_result, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
