// DESCRIPTION: Verilator: Verilog Test module
//
// A generate condition reading, by an upward reference, the type of a variable of a function/task
// of the module instantiating it, of a width set by a parameter, in its only instantiating
// module, directly and through a module between, and an instance of the name nearer than a
// function/task of the name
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
  if ($bits(f.x) == 7) begin : g
    initial arm = 7;
  end
  else begin : g
    initial arm = 13;
  end
endmodule

module mid;
  leaf u ();
endmodule

module pw #(
    parameter int W = 1
);
  task f();
    logic [W-1:0] x;
  endtask
  leaf u ();
endmodule

module pm #(
    parameter int W = 7
);
  task f();
    logic [W-1:0] x;
  endtask
  mid m ();
endmodule

module s7;
  bit [6:0] x;
endmodule

module pc;
  s7 f ();
  leaf u ();
endmodule

module grand;
  task f();
    logic [12:0] x;
  endtask
  pc c ();
endmodule

module t;
  pw #(.W(7)) a ();
  pw #(.W(13)) b ();
  pm c ();
  pm #(.W(13)) d ();
  grand e ();
  initial $finish;
  final begin
    `checkd(a.u.arm, 7);
    `checkd(b.u.arm, 13);
    `checkd(c.m.u.arm, 7);
    `checkd(d.m.u.arm, 13);
    `checkd(e.c.u.arm, 7);
    $write("*-* All Finished *-*\n");
  end
endmodule
