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

// An automatic variable read by a generate condition, illegal, still builds with HIERAUTO
// waived
module leafa;
  int arm;
  /* verilator lint_off HIERAUTO */
  if ($bits(f.x) == 6) begin : g
    /* verilator lint_on HIERAUTO */
    initial arm = 6;
  end
  else begin : g
    initial arm = 10;
  end
endmodule

// The same read by a generate case and a generate loop
module leafc;
  /* verilator lint_off HIERAUTO */
  case ($bits(
      f.x
  ))
    6: begin : g
    end
    default:
    begin : g
    end
  endcase
  case (1'b1)
    $bits(
        f.x
    ) == 6: begin : gi
    end
    default:
    begin : gi
    end
  endcase
  for (genvar k = 0; k < $bits(f.x); ++k) begin : gl
  end
  /* verilator lint_on HIERAUTO */
endmodule

module pa;
  task automatic f();
    logic [5:0] x;
  endtask
  leafa u ();
  leafc c ();
endmodule

module qa;
  task automatic f();
    logic [9:0] x;
  endtask
  leafa u ();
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
  task f(input logic [6:0] x);
  endtask
  function logic [4:0] g();
    return 1;
  endfunction
  leafp u ();
endmodule

module qp;
  task f(input logic [12:0] x);
  endtask
  function logic [5:0] g();
    return 1;
  endfunction
  leafp u ();
endmodule

module t;
  p a ();
  q b ();
  pg ag ();
  qg bg ();
  pa aa ();
  qa ba ();
  pn an ();
  pw #(7) aw ();
  pw #(13) bw ();
  pp ap ();
  qp bp ();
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
    $write("*-* All Finished *-*\n");
  end
endmodule
