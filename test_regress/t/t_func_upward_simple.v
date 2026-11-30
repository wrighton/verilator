// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A task or function called by a simple name not declared in the module, a package it imports
// or the compilation unit is the one of that name in the module above, the instantiating one
// first, so of each instance (IEEE 1800-2023 23.8, 23.8.1)

package pkg;
  function automatic int which();
    return 100;
  endfunction
endpackage

function automatic int unit_which();
  return 200;
endfunction

// Test: of the instantiating interface
interface child_if;
  task automatic poke();
    put(8'h5a);
  endtask
endinterface
interface parent_if;
  logic [7:0] last;
  task automatic put(input logic [7:0] v);
    last = v;
  endtask
  child_if c ();
endinterface

// Test: of each of two instantiating modules, a task and a function, also of a continuous
// assignment, and one in a generate block
module leaf (
    input logic [7:0] x
);
  int got;
  logic [7:0] y;
  assign y = add(x);
  task automatic run();
    record(int'(add(8'd1)));
  endtask
endmodule
module parent_a (
    input logic [7:0] x
);
  int got;
  function automatic logic [7:0] add(input logic [7:0] v);
    return v + 8'd1;
  endfunction
  task automatic record(input int v);
    got = v;
  endtask
  leaf l (.x(x));
  if (1) begin : g
    leaf l (.x(x));
  end
endmodule
module parent_b (
    input logic [7:0] x
);
  int got;
  function automatic logic [7:0] add(input logic [7:0] v);
    return v + 8'd2;
  endfunction
  task automatic record(input int v);
    got = v + 10;
  endtask
  leaf l (.x(x));
endmodule

// Test: of the generate block holding the instance, else of the blocks or module around it
module gen_leaf (
    output int o
);
  assign o = gen();
endmodule
module gen_top (
    output int o_if,
    output int o_none,
    output int o_for,
    output int o_outer
);
  function automatic int gen();
    return 1;
  endfunction
  if (1) begin : g_if
    function automatic int gen();
      return 7;
    endfunction
    gen_leaf l (.o(o_if));
  end
  if (1) begin : g_none
    gen_leaf l (.o(o_none));
  end
  for (genvar i = 0; i < 1; ++i) begin : g_for
    function automatic int gen();
      return 9;
    endfunction
    gen_leaf l (.o(o_for));
  end
  if (1) begin : g_outer
    function automatic int gen();
      return 3;
    endfunction
    if (1) begin : g_inner
      gen_leaf l (.o(o_outer));
    end
  end
endmodule

// Test: of each specialization of a parameterized module
module spec_leaf (
    output int o
);
  assign o = spec();
endmodule
module spec_top #(
    parameter int P = 1
) (
    output int o
);
  function automatic int spec();
    return P;
  endfunction
  spec_leaf l (.o(o));
endmodule

// Test: two levels up, past a module without it
module deep_leaf;
  int got;
  initial got = deep();
endmodule
module deep_mid;
  deep_leaf l ();
endmodule
module deep_top;
  function automatic int deep();
    return 7;
  endfunction
  deep_mid m ();
endmodule

// Test: a name declared in the module, imported, or in the compilation unit is not looked for
// above
module shadow_leaf;
  import pkg::*;
  int local_got, pkg_got, unit_got;
  function automatic int local_which();
    return 1;
  endfunction
  initial begin
    local_got = local_which();
    pkg_got = which();
    unit_got = unit_which();
  end
endmodule
module shadow_top;
  function automatic int local_which();
    return 2;
  endfunction
  function automatic int which();
    return 3;
  endfunction
  function automatic int unit_which();
    return 4;
  endfunction
  shadow_leaf l ();
endmodule

module t;
  logic [7:0] x = 8'd10;
  parent_if p ();
  parent_a a (.x(x));
  parent_b b (.x(x));
  deep_top d ();
  int o_spec4, o_spec6;
  spec_top #(.P(4)) s4 (.o(o_spec4));
  spec_top #(.P(6)) s6 (.o(o_spec6));
  int o_if, o_none, o_for, o_outer;
  gen_top gt (
      .o_if(o_if),
      .o_none(o_none),
      .o_for(o_for),
      .o_outer(o_outer)
  );
  shadow_top s ();

  initial begin
    #1;
    p.c.poke();
    `checkd(p.last, 8'h5a);
    `checkd(a.l.y, 11);
    `checkd(a.g.l.y, 11);
    `checkd(b.l.y, 12);
    a.l.run();
    `checkd(a.got, 2);
    a.g.l.run();
    `checkd(a.got, 2);
    b.l.run();
    `checkd(b.got, 13);
    `checkd(d.m.l.got, 7);
    `checkd(o_spec4, 4);
    `checkd(o_spec6, 6);
    `checkd(o_if, 7);
    `checkd(o_none, 1);
    `checkd(o_for, 9);
    `checkd(o_outer, 3);
    `checkd(s.l.local_got, 1);
    `checkd(s.l.pkg_got, 100);
    `checkd(s.l.unit_got, 200);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
