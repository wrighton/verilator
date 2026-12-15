// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Classes without constraints: constraint_mode() of their objects has nothing to set
class NoConstr;
  rand int m_x;

  function void all_off();
    constraint_mode(0);
  endfunction
endclass

class Base;
  int m_y;
endclass

class Derived extends Base;
  rand int m_z;
endclass

module t;
  int res;
  NoConstr obj = new;
  int calls = 0;

  function automatic NoConstr get_obj();
    ++calls;
    return obj;
  endfunction

  function automatic bit get_mode();
    ++calls;
    return 0;
  endfunction

  initial begin
    static Derived der = new;
    static Base base = der;
    obj.constraint_mode(0);
    obj.all_off();
    der.constraint_mode(0);
    base.constraint_mode(1);
    // Test: the object and argument are still evaluated once
    get_obj().constraint_mode(1);
    `checkd(calls, 1);
    obj.constraint_mode(get_mode());
    `checkd(calls, 2);
    res = obj.randomize() with {m_x == 7;};
    `checkd(res, 1);
    `checkd(obj.m_x, 7);
    res = der.randomize() with {m_z == 9;};
    `checkd(res, 1);
    `checkd(der.m_z, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
