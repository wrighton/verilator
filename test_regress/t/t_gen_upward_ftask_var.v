// DESCRIPTION: Verilator: Verilog Test module
//
// Generate conditions and expressions of a module instantiated in different modules reading,
// by an upward reference, a static variable of a function/task of the module instantiating it
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module leaf;
  int arm;
  int bits;
  if ($bits(f.x) == 7) begin : g
    initial arm = 7;
  end
  else begin : g
    initial arm = 13;
  end
  initial bits = $bits(f.x);
endmodule

module mid;
  leaf u ();
endmodule

module p;
  // Generate blocks of other names before the function/task
  if (1) begin : gi
  end
  else begin : ge
  end
  case (1)
    1: begin : gc
    end
    default:
    begin : gd
    end
  endcase
  for (genvar gv = 0; gv < 1; ++gv) begin : gf
  end
  task f();
    logic [6:0] x;
  endtask
  leaf u ();
  mid m ();
endmodule

module q;
  function void f();
    logic [12:0] x;
  endfunction
  leaf u ();
  mid m ();
endmodule

// The function/task in a generate block of the module instantiating
module pg;
  if (1) begin : gb
    task f();
      logic [6:0] x;
    endtask
    leaf u ();
    mid m ();
  end
endmodule

module qg;
  if (1) begin : gb
    task f();
      logic [8:0] x;
    endtask
    leaf u ();
    mid m ();
  end
endmodule

// A same-named variable in a block of the function/task
module pn;
  task f();
    logic [6:0] x;
    begin : b
      logic [12:0] x;
    end
  endtask
  leaf u ();
endmodule

// A parameterized instantiating module
module pw #(
    parameter int W = 1
);
  task f();
    logic [W-1:0] x;
  endtask
  leaf u ();
endmodule

// A port of a static task and the return variable of a static function
module leafp;
  int bits, rbits;
  initial begin
    bits = $bits(f.x);
    rbits = $bits(g.g);
  end
endmodule

module pp;
  task f(input int w, input logic [6:0] x);
  endtask
  function logic [4:0] g();
    return 1;
  endfunction
  leafp u ();
endmodule

module qp;
  task f(input int w, input logic [12:0] x);
  endtask
  function logic [5:0] g();
    return 1;
  endfunction
  leafp u ();
endmodule

// An instance of the name, not a function/task, in each instantiating module
module s7;
  bit [6:0] x;
endmodule

module s9;
  bit [8:0] x;
endmodule

module pi7;
  s7 f ();
  leaf u ();
endmodule

module pi9;
  s9 f ();
  leaf u ();
endmodule

module t;
  p a ();
  q b ();
  pg ag ();
  qg bg ();
  pn an ();
  pw #(7) aw ();
  pw #(13) bw ();
  pp ap ();
  qp bp ();
  pi5 ci ();
  pi7 ai ();
  pi9 bi ();
  initial $finish;
  final begin
    `checkd(a.u.arm, 7);
    `checkd(a.u.bits, 7);
    `checkd(b.u.arm, 13);
    `checkd(b.u.bits, 13);
    `checkd(a.m.u.arm, 7);
    `checkd(b.m.u.arm, 13);
    `checkd(ag.gb.u.arm, 7);
    `checkd(ag.gb.u.bits, 7);
    `checkd(bg.gb.u.arm, 13);
    `checkd(bg.gb.u.bits, 9);
    `checkd(ag.gb.m.u.arm, 7);
    `checkd(bg.gb.m.u.bits, 9);

    `checkd(an.u.arm, 7);
    `checkd(an.u.bits, 7);
    `checkd(aw.u.arm, 7);
    `checkd(bw.u.arm, 13);
    `checkd(bw.u.bits, 13);
    `checkd(ap.u.bits, 7);
    `checkd(ap.u.rbits, 5);
    `checkd(bp.u.bits, 13);
    `checkd(bp.u.rbits, 6);
    `checkd(ai.u.arm, 7);
    `checkd(ai.u.bits, 7);
    `checkd(bi.u.arm, 13);
    `checkd(bi.u.bits, 9);
    `checkd(ci.u.arm, 13);
    `checkd(ci.u.bits, 5);
    $write("*-* All Finished *-*\n");
  end
endmodule

// Declared after the instances, as the instance of the name
module pi5;
  s5 f ();
  leaf u ();
endmodule

module s5;
  bit [4:0] x;
endmodule
