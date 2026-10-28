// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Default argument values given only in the extern prototype (IEEE 1800-2023 8.24)
class Cls;
  static int s_default = 7;
  int m_default = 9;
  extern function int verbosity(int severity, int verb = (severity == 1) ? 100 : 200);
  extern function int nonconst(int a = s_default + 1, int b = m_default);
  extern function int both(int a = 4);
  class SubCls;
    extern function int sub(int x = 3);
  endclass
endclass

function int Cls::verbosity(int severity, int verb);
  return verb;
endfunction

function int Cls::nonconst(int a, int b);
  int result;
  result = a * 100 + b;
  return result;
endfunction

function int Cls::both(int a = 4);
  return a;
endfunction

function int Cls::SubCls::sub(int x);
  return x;
endfunction

class AddCls;
  // Defaults written only in the extern prototype
  extern virtual function int add(bit [7:0] a = 8'd3, bit [15:0] b = 16'd500);
endclass

function int AddCls::add(bit [7:0] a, bit [15:0] b);
  return int'(a) + int'(b);
endfunction

// A derived class calling add by an argument's name, with the other one's default
class AddSub extends AddCls;
  function int run();
    return add(.b(16'd9));
  endfunction
endclass

class ClsParam #(int W = 4);
  extern function int width(int a = W);
endclass

function int ClsParam::width(int a);
  return a;
endfunction

class Comp;
  string m_name;
  Comp m_parent;
  extern function new(string name = "comp", Comp parent = null);
endclass

function Comp::new(string name, Comp parent);
  m_name = name;
  m_parent = parent;
endfunction

module t;
  initial begin
    Cls c;
    Cls::SubCls s;
    ClsParam #(6) p;
    c = new;
    s = new;
    p = new;

    begin
      automatic AddCls a = new;
      automatic AddSub d = new;
      `checkd(a.add(), 503);
      `checkd(a.add(8'd10), 510);
      `checkd(a.add(.b(16'd7)), 10);
      `checkd(a.add(8'd10, 16'd20), 30);
      `checkd(d.run(), 12);
      a = d;
      `checkd(a.add(.a(8'd1)), 501);
    end
    `checkd(c.verbosity(1), 100);
    `checkd(c.verbosity(2), 200);
    `checkd(c.verbosity(2, 3), 3);
    `checkd(c.nonconst(), 809);
    Cls::s_default = 1;
    c.m_default = 3;
    `checkd(c.nonconst(), 203);
    `checkd(c.nonconst(.b(5)), 205);
    `checkd(c.both(), 4);
    `checkd(s.sub(), 3);
    `checkd(p.width(), 6);

    begin
      Comp top;
      Comp child;
      top = new;
      `checks(top.m_name, "comp");
      `checkd(top.m_parent == null, 1);
      child = new("child", top);
      `checks(child.m_name, "child");
      `checkd(child.m_parent == top, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
