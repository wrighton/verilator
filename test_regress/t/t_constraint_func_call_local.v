// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Functions called in constraints (IEEE 1800-2023 18.5.11) whose return value reads variables
// that inlining it into the constraint cannot substitute

package pkg;
  // Static function: its return value has no initializer
  function bit [7:0] f_part(bit [7:0] d);
    f_part = d;
    f_part[1] = 1'b1;
  endfunction
endpackage

// Of an argument and the member of another object
class Foo;
  int x = 1;
  static int off = 0;
  static Foo inst;
  static function Foo cur_inst();
    return inst;
  endfunction
  function int calc(int d);
    return d * x;
  endfunction
  function int calc_off(int d);
    return d + off;
  endfunction
endclass

class Cls;
  rand int b0;
  rand int b1;
  rand int b2;
  rand int b3;
  rand int b4;
  rand int b_other;
  rand int b5;
  int given;
  // A local handle, initialized in its declaration or assigned later
  extern function int f_a(int d);
  function int f_b(int d);
    Foo hdl;
    hdl = Foo::cur_inst();
    return hdl.x - d;
  endfunction
  function bit f_c(int a, int b);
    int sum = a + b;
    return sum > 60;
  endfunction
  constraint c_b0 {b0 == f_a(arg);}
  constraint c_b1 {b1 == f_b(arg);}
  constraint c_b2 {b2 == Foo::cur_inst().calc(arg);}
  constraint c_b3 {b3 == Foo::cur_inst().calc_off(arg);}
  // With a random argument
  constraint c_b4 {b4 == given;}
  constraint c_other {b_other == given / 2;}
  constraint c_lparam {b_lparam == f_lparam(b4);}
  constraint c_unused {b_unused == f_unused(b4);}
  constraint c_b5 {
    if (f_c(b4, b_other)) b5 == 100 + given;
    else b5 == -1;
  }
  rand int b_int;
  rand int b_unused;
  rand int b_ret;
  rand int b_port;
  rand bit [7:0] b_part;
  rand bit [7:0] b_pkg_part;
  rand bit [7:0] b_low;
  rand int b_uninit;
  rand int b_lparam;
  rand int arg;  // Used with rand_mode(0), so the functions see its current value
  function int f_int(int d);
    int t = d * 2;
    return t + 1;
  endfunction
  function int f_ret(int d);
    f_ret = f_ret + d;
  endfunction
  function int f_port(int d);
    d = d + 1;
    return d * 2;
  endfunction
  function bit [7:0] f_part(bit [7:0] d);
    f_part = d;
    f_part[0] = 1'b1;
  endfunction
  function bit [7:0] f_low(bit [7:0] d);
    f_low[3:0] = d[3:0];
  endfunction
  function int f_uninit(int d);
    int t;
    return d + t;
  endfunction
  function int f_lparam(int d);
    localparam int K = 3;
    return d + K;
  endfunction
  function int f_unused(int d);
    int t = 5;
    return d + 1;
  endfunction
  constraint c_int {b_int == f_int(arg);}
  constraint c_ret {b_ret == f_ret(arg);}
  constraint c_port {b_port == f_port(arg);}
  constraint c_part {b_part == f_part(arg[7:0]);}
  constraint c_pkg_part {b_pkg_part == pkg::f_part(arg[7:0]);}
  constraint c_low {b_low == f_low(arg[7:0]);}
  constraint c_uninit {b_uninit == f_uninit(arg);}
endclass

function int Cls::f_a(int d);
  Foo hdl2 = Foo::cur_inst();
  return 3 * d + hdl2.x;
endfunction

module t;
  initial begin
    automatic Cls obj = new;
    int randomize_result;
    Foo::inst = new;
    obj.arg.rand_mode(0);
    for (int i = 0; i < 10; ++i) begin
      obj.arg = i * 7;
      Foo::inst.x = 20 - i;
      Foo::off = i * i;
      obj.given = i * 14;
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1)
      `checkd(obj.b_int, i * 14 + 1)
      `checkd(obj.b_ret, i * 7)
      `checkd(obj.b_port, i * 14 + 2)
      `checkd(obj.b_part, 8'((i * 7) | 1))
      `checkd(obj.b_pkg_part, 8'((i * 7) | 2))
      `checkd(obj.b_low, 8'((i * 7) & 15))
      `checkd(obj.b_uninit, i * 7)
      `checkd(obj.b0, i * 20 + 20)
      `checkd(obj.b1, 20 - i * 8)
      `checkd(obj.b2, i * 140 - i * i * 7)
      `checkd(obj.b3, i * (7 + i))
      `checkd(obj.b4, i * 14)
      `checkd(obj.b_lparam, i * 14 + 3)
      `checkd(obj.b_unused, i * 14 + 1)
      `checkd(obj.b5, i < 3 ? -1 : 100 + i * 14)
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
