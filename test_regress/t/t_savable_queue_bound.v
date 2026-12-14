// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A bounded queue restored from the save (--savable) of a model whose bound is larger keeps only
// the elements within its own bound
module t (
    input clk
);
  integer cyc = 0;
  bit restored = 0;
  int q[$:`BOUND];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if ($test$plusargs("save_restore") != 0 && !restored) begin
      restored = 1;
      `checkd(q.size(), `BOUND + 1);
      `checkd(q[0], 11);
      `checkd(q[`BOUND], 11 + `BOUND);
    end
    if (cyc == 0) begin
      q = '{11, 12, 13, 14};
    end
    else if (cyc == 99) begin
      `checkd(q.size(), `BOUND == 3 ? 4 : 2);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
