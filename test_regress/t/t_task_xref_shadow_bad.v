// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A name in a task or function written before the block it would name, whose first name is a
// data object then, selects that object (IEEE 1800-2023 23.7)

package p;
  typedef struct {int w;} st_t;
  st_t pg;
endpackage

class C;
  function void f();
    cg.w = 4;  // BAD: member of cg, not supported
    begin : cg
      static int w;
    end
  endfunction
  p::st_t cg;
endclass

module int_shadow;
  int g;
  function void f();
    g.w = 4;  // BAD: g has no member w
    begin : g
      static int w;
    end
  endfunction
endmodule

module t;
  import p::*;
  p::st_t g;
  function void fs();
    g.w = 4;  // BAD: member of g, not supported
    begin : g
      static int w;
    end
  endfunction
  function void fp();
    pg.w = 4;  // BAD: member of p::pg, not supported
    begin : pg
      static int w;
    end
  endfunction
  int_shadow u ();
  C c;
  initial begin
    c = new;
    c.f();
    fs();
    fp();
    u.f();
  end
endmodule
