// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
class Cls;
  int m;
  function automatic int f(output int o = m);
    o = 1;
    return 2;
  endfunction
endclass

class Holder;
  Cls obj = new;
  rand int r;
  constraint c_omit {r == obj.f();}  // Bad: a function writing an argument in a constraint
  function void inline_omit();
    void'(randomize() with {r == obj.f();});  // Bad: ... in an inline constraint
  endfunction
endclass

module conn (
    input int a
);
endmodule

module sub (
    input int i
);
  task automatic t_input(output int o = i);
    o = 1;
  endtask
  initial t_input();  // Bad: an input is not written
endmodule

module t;
  int v;
  real r;
  task automatic t_inout(inout int io = v + 1);
    io = io + 1;
  endtask
  task automatic t_conv(inout real io = $itor(v));
    io = 2.5;
  endtask
  task automatic t_neg(inout int io = -v);
    io = 3;
  endtask
  function automatic void f_out(output int o = v * 2);
    o = 1;
  endfunction
  function automatic void f_conv(output int o = $rtoi(r));
    o = 1;
  endfunction
  const int c = 5;
  task automatic t_const(output int o = c);
    o = 1;
  endtask
  task automatic t_const_io(inout int io = c);
    io = 1;
  endtask
  sub u_sub (.i(v));
  Cls obj = new;
  wire [31:0] w = obj.f();  // Bad: a function writing an argument called outside procedural code
  conn u_conn (.a(obj.f()));  // Bad: ... in an instance connection
  covergroup cg;
    coverpoint obj.f();  // Bad: ... in a coverpoint
  endgroup
  initial begin
    t_inout();  // Bad: the default is not an lvalue
    t_conv();  // Bad: a conversion is not an lvalue
    t_neg();  // Bad: an expression is not an lvalue
    f_out();  // Bad: the default is not an lvalue
    f_conv();  // Bad: a conversion is not an lvalue
    t_const();  // Bad: a const variable is not written
    t_const_io();  // Bad: a const variable is not written
  end
endmodule
