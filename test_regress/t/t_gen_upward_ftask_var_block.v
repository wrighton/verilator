// DESCRIPTION: Verilator: Verilog Test module
//
// A generate condition reading, by an upward reference, a variable in a named block of a
// function/task of the module instantiating it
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
  if ($bits(f.b.x) == 4) begin : g
    initial arm = 4;
  end
  else begin : g
    initial arm = 1;
  end
endmodule

module p;
  task f();
    begin : b
      logic [3:0] x;
    end
  endtask
  leaf u ();
endmodule

module t;
  p a ();
  initial $finish;
  final begin
    `checkd(a.u.arm, 4);
    $write("*-* All Finished *-*\n");
  end
endmodule
