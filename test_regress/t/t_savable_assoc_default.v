// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The defaults of an associative array, one a literal gives and that of its element type, survive
// a save and restore (--savable)
module t (
    input clk
);
  integer cyc = 0;
  int a1[int];
  int a2[int];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      a1 = '{1: 1, default: 8};
      a2 = '{1: 1};
    end
    else if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        $stop;
      end
    end
    else if (cyc == 99) begin
      `checkd(a1[5], 8);
      `checkd(a2[5], 0);
      // A literal without a default restores the type's
      a1 = '{3: 3};
      `checkd(a1[2], 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
