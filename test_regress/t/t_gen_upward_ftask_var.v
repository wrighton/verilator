// DESCRIPTION: Verilator: Verilog Test module
//
// Generate conditions and expressions of a module instantiated in different modules reading,
// by an upward reference, a static variable of a function/task of the module instantiating it
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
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

// An automatic variable read by a generate condition, which reports HIERAUTO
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

module pa;
  task automatic f();
    logic [5:0] x;
  endtask
  leafa u ();
endmodule

module qa;
  task automatic f();
    logic [9:0] x;
  endtask
  leafa u ();
endmodule

module t;
  p a ();
  q b ();
  pg ag ();
  qg bg ();
  pa aa ();
  qa ba ();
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
    `checkd(aa.u.arm, 6);
    `checkd(ba.u.arm, 10);
    $write("*-* All Finished *-*\n");
  end
endmodule
