// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Obj;
  int v;
endclass

interface ifc;
  Obj harr[2];
  int seed;
  modport rd(input harr, input seed);
endinterface

class Cls;
  function void set(output int o);
    o = 5;
  endfunction
endclass

module sub (
    ifc.rd p
);
  Cls c;
  initial begin
    c = new;
    // Only the selected handle is read; the index writes 'seed'
    c.set(p.harr[$random(p.seed) & 1].v);
  end
endmodule

module t;
  ifc i ();
  sub u (.p(i));
endmodule
