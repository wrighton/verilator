// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The ordering of a rand member object's variables, solved with the constraints of an object
// holding it, also through two and three levels of member objects (IEEE 1800-2023 18.5.9)

class Leaf;
  rand bit [7:0] x;
  rand bit y;
  // Without the ordering, y would almost never be 1
  constraint c_order {
    solve y before x;
    y -> x == 0;
  }
endclass

class Mid;
  rand Leaf leaf;
  function new();
    leaf = new;
  endfunction
endclass

class Outer;
  rand Mid mid;
  function new();
    mid = new;
  endfunction
endclass

// Each holder solves one ordering, as several orderings in one solve are not spread evenly
class Holder2;
  rand Mid mid;
  constraint c_x {mid.leaf.x != 8'd255;}
  function new();
    mid = new;
  endfunction
endclass

class Holder3;
  rand Outer outer;
  constraint c_x {outer.mid.leaf.x != 8'd255;}
  function new();
    outer = new;
  endfunction
endclass

// A member of an object of an array of objects: of this object's array, also of an element's
// own constraints, and a member of a member object of an object of a member object's array
class ObjReg;
  rand Leaf f;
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

class HolderElem;
  rand ObjReg o[2];
  rand bit [7:0] v;
  constraint c_v {
    o[1].w -> v == 0;
    solve o[1].w before v;
  }
  function new();
    foreach (o[i]) o[i] = new;
  endfunction
endclass

class HolderElemMember;
  rand ObjBlock b;
  rand bit s;
  constraint c_s {
    foreach (b.regs[i]) {
      s -> b.regs[i].f.x == 0;
      solve s before b.regs[i].f.x;
    }
  }
  function new();
    b = new;
  endfunction
endclass

// Bits of members of member objects of objects of an array, each set by an element of a
// two-dimensional array named by the ordering
class HolderElemBits;
  rand ObjBlock b;
  rand bit [3:0] help[2][8];
  constraint c_bits {
    foreach (b.regs[i]) {
      foreach (help[i/2][p]) {
        solve help[i/2][p] before b.regs[i].f.x;
        if (help[i/2][p] == 4'(i % 2)) {
          b.regs[i].f.x[p] == 1'b1;
        } else {
          b.regs[i].f.x[p] == 1'b0;
        }
      }
    }
  }
  function new();
    b = new;
  endfunction
endclass

// An element of an array of a member object, named by the ordering
class ArrMid;
  rand bit [7:0] arr[2];
endclass

class HolderMemberElem;
  rand ArrMid m;
  rand bit [7:0] v;
  constraint c_v {
    solve m.arr[1] before v;
    v != m.arr[1];
  }
  function new();
    m = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder2 h2 = new;
    automatic Holder3 h3 = new;
    automatic HolderElem he = new;
    automatic HolderElemMember hm = new;
    automatic HolderElemBits hb = new;
    automatic HolderMemberElem hme = new;
    automatic int elem_ones = 0;
    automatic int member_ones = 0;
    automatic int randomize_result;
    automatic int ones2 = 0;
    automatic int ones3 = 0;
    repeat (40) begin
      randomize_result = h2.randomize();
      `checkd(randomize_result, 1);
      if (h2.mid.leaf.y) begin
        `checkd(h2.mid.leaf.x, 0);
        ++ones2;
      end
      randomize_result = h3.randomize();
      `checkd(randomize_result, 1);
      if (h3.outer.mid.leaf.y) begin
        `checkd(h3.outer.mid.leaf.x, 0);
        ++ones3;
      end
    end
    `checkd(ones2 > 5, 1'b1);
    `checkd(ones3 > 5, 1'b1);
    repeat (40) begin
      randomize_result = he.randomize();
      `checkd(randomize_result, 1);
      if (he.o[1].w) begin
        `checkd(he.v, 0);
        ++elem_ones;
      end
      randomize_result = hm.randomize();
      `checkd(randomize_result, 1);
      if (hm.s) begin
        foreach (hm.b.regs[i]) `checkd(hm.b.regs[i].f.x, 0);
        ++member_ones;
      end
      randomize_result = hme.randomize();
      `checkd(randomize_result, 1);
      `checkd(hme.v != hme.m.arr[1], 1'b1);
      randomize_result = hb.randomize();
      `checkd(randomize_result, 1);
      foreach (hb.b.regs[i]) begin
        for (int p = 0; p < 8; ++p) begin
          `checkd(hb.b.regs[i].f.x[p], hb.help[i/2][p] == 4'(i % 2));
        end
      end
    end
    `checkd(elem_ones > 5, 1'b1);
    `checkd(member_ones > 5, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
