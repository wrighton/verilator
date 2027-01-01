// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// constraint_mode() on one constraint, called in a class extending a parameterized class with
// its default parameters, changes only that constraint (IEEE 1800-2023 18.9)

class Base #(int N = 0);
  rand bit [7:0] a;
  rand bit [7:0] b;
  constraint ca {a == 1;}
  constraint cb {b == 2;}
endclass

class Cls extends Base;
  function void off();
    ca.constraint_mode(0);
  endfunction
  function int mode();
    return ca.constraint_mode();
  endfunction
endclass

class ClsThis extends Base;
  function void off();
    this.ca.constraint_mode(0);
  endfunction
endclass

class ClsSuper extends Base;
  function void off();
    super.ca.constraint_mode(0);
  endfunction
endclass

class Mid extends Base;
endclass

class ClsTwo extends Mid;
  function void off();
    ca.constraint_mode(0);
  endfunction
endclass

class SoftBase #(int N = 0);
  rand bit [7:0] a;
  rand bit [7:0] b;
  constraint ca {a == 1;}
  constraint cb {soft b == 2;}
endclass

class ClsSoft extends SoftBase;
  function void off();
    ca.constraint_mode(0);
  endfunction
endclass

class StaticBase #(int N = 0);
  rand bit [7:0] a;
  rand bit [7:0] b;
  constraint ca {a == 1;}
  static constraint cb {b == 2;}
endclass

class ClsStatic extends StaticBase;
  function void off();
    ca.constraint_mode(0);
  endfunction
endclass

module t;
  int ok;
  Cls c;
  ClsThis ct;
  ClsSuper cs;
  ClsTwo c2;
  ClsSoft cf;
  ClsStatic cc;

  initial begin
    c = new;
    `checkd(c.mode(), 1);
    c.off();
    `checkd(c.mode(), 0);
    `checkd(c.cb.constraint_mode(), 1);
    repeat (20) begin
      ok = c.randomize();
      `checkd(ok, 1);
      `checkd(c.b, 2);
    end

    ct = new;
    ct.off();
    `checkd(ct.ca.constraint_mode(), 0);
    `checkd(ct.cb.constraint_mode(), 1);
    repeat (20) begin
      ok = ct.randomize();
      `checkd(ok, 1);
      `checkd(ct.b, 2);
    end

    cs = new;
    cs.off();
    `checkd(cs.ca.constraint_mode(), 0);
    `checkd(cs.cb.constraint_mode(), 1);
    repeat (20) begin
      ok = cs.randomize();
      `checkd(ok, 1);
      `checkd(cs.b, 2);
    end

    c2 = new;
    c2.off();
    `checkd(c2.ca.constraint_mode(), 0);
    `checkd(c2.cb.constraint_mode(), 1);
    repeat (20) begin
      ok = c2.randomize();
      `checkd(ok, 1);
      `checkd(c2.b, 2);
    end

    cf = new;
    cf.off();
    `checkd(cf.cb.constraint_mode(), 1);
    repeat (20) begin
      ok = cf.randomize();
      `checkd(ok, 1);
      `checkd(cf.b, 2);
    end

    cc = new;
    cc.off();
    `checkd(cc.ca.constraint_mode(), 0);
    `checkd(cc.cb.constraint_mode(), 1);
    repeat (20) begin
      ok = cc.randomize();
      `checkd(ok, 1);
      `checkd(cc.b, 2);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
