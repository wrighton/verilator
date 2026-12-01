// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A class solving more objects with the objects read through non-rand class handles of its
// readers does not keep another class's reader from being solved with the object it reads
// (IEEE 1800-2023 18.5.8)

class Cfg;
  rand bit [7:0] x;
  constraint c {x inside {[1 : 200]};}
endclass

class Leaf;
  rand bit [7:0] x;
  constraint c {x < 8'd250;}
endclass

class Box;
  rand Leaf leaf;
  function new;
    leaf = new;
  endfunction
endclass

class Rd;
  Leaf rd;
  rand bit [7:0] v;
  constraint c {rd != null -> v == rd.x;}
endclass

class CfgRd;
  Cfg cfg;
  rand bit [7:0] v;
  constraint c {cfg != null -> v == cfg.x;}
endclass

// Reads an object held deeper by its holder
class Near1;
  rand Rd r;
  rand Box b;
  function new;
    r = new;
    b = new;
    r.rd = b.leaf;
  endfunction
endclass

// More readers of an object it holds than the objects a coupling may add
class Wide;
  rand Cfg cfg;
  rand CfgRd r0, r1, r2, r3, r4, r5, r6, r7, r8, r9;
  rand CfgRd r10, r11, r12, r13, r14, r15, r16, r17, r18, r19;
  function new;
    cfg = new;
    r0 = new;
    r1 = new;
    r2 = new;
    r3 = new;
    r4 = new;
    r5 = new;
    r6 = new;
    r7 = new;
    r8 = new;
    r9 = new;
    r10 = new;
    r11 = new;
    r12 = new;
    r13 = new;
    r14 = new;
    r15 = new;
    r16 = new;
    r17 = new;
    r18 = new;
    r19 = new;
    r0.cfg = cfg;
    r1.cfg = cfg;
    r2.cfg = cfg;
    r3.cfg = cfg;
    r4.cfg = cfg;
    r5.cfg = cfg;
    r6.cfg = cfg;
    r7.cfg = cfg;
    r8.cfg = cfg;
    r9.cfg = cfg;
    r10.cfg = cfg;
    r11.cfg = cfg;
    r12.cfg = cfg;
    r13.cfg = cfg;
    r14.cfg = cfg;
    r15.cfg = cfg;
    r16.cfg = cfg;
    r17.cfg = cfg;
    r18.cfg = cfg;
    r19.cfg = cfg;
  endfunction
endclass

// As Near1, coupled after Wide
class Near2;
  rand Rd r;
  rand Box b;
  function new;
    r = new;
    b = new;
    r.rd = b.leaf;
  endfunction
endclass

module t;
  initial begin
    automatic Near1 n1 = new;
    automatic Wide w = new;
    automatic Near2 n2 = new;
    automatic int result;
    repeat (20) begin
      result = n1.randomize();
      `checkd(result, 1);
      `checkd(n1.r.v, n1.b.leaf.x);
      result = w.randomize();
      `checkd(result, 1);
      `checkd(w.r0.v, w.cfg.x);
      `checkd(w.r19.v, w.cfg.x);
      result = n2.randomize();
      `checkd(result, 1);
      `checkd(n2.r.v, n2.b.leaf.x);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
