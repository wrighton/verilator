// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A model whose queues hold queues of other bounds, or fixed arrays of other shapes, is another
// model, so refuses the save (--savable) of this one
typedef int row_t[$:`BOUND];
typedef int grid_t[`ROWS][`COLS];
typedef int cells_t[`AROWS][6/`AROWS];
module t (
    input clk
);
  integer cyc = 0;
  int zq[$:0];
  row_t nq[$:3];
  grid_t gq[$];
  cells_t ca[int];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      zq = '{71};
      nq = '{'{31}, '{41, 42}};
      gq.push_back(gq[0]);
      ca[5] = ca[4];
    end
    else if (cyc == 99) begin
      `checkd(zq.size(), 1);
      `checkd(nq.size(), 2);
      `checkd(gq.size(), 1);
      `checkd(ca.size(), 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
