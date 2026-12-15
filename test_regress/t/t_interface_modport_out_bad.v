// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Obj;
  int v;
endclass

interface ifc;
  int x;
  Obj h;
  modport rd(input x, input h);
endinterface

class Cls;
  function void set(output int o);
    o = 5;
  endfunction
  function void set_h(output Obj o);
    o = new;
  endfunction
  function void inout_h(inout Obj o);
    o = new;
  endfunction
  function void ref_h(ref Obj o);
    o = new;
  endfunction
endclass

module sub (
    ifc.rd p
);
  Cls c;
  initial begin
    c = new;
    // Output argument of a class method call
    c.set(p.x);
    // Also for the handle itself, not just a member of its object
    c.set_h(p.h);
    c.inout_h(p.h);
    c.ref_h(p.h);
  end
endmodule

module t;
  ifc i ();
  sub u (.p(i));
endmodule
