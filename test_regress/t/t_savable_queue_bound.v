// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A bounded queue, and one of bounded queues, restored from the save (--savable) of a model whose
// bounds are larger keep only the elements within their own bounds, with one warning each
typedef int row_t[$:`BOUND];
module t (
    input clk
);
  integer cyc = 0;
  bit restored = 0;
  int q[$:`BOUND];
  row_t nq[$:`BOUND];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if ($test$plusargs("save_restore") != 0 && !restored) begin
      restored = 1;
      `checkd(q.size(), `BOUND + 1);
      `checkd(q[0], 11);
      `checkd(q[`BOUND], 11 + `BOUND);
      `checkd(nq.size(), `BOUND + 1);
      `checkd(nq[0].size(), 1);
      `checkd(nq[0][0], 31);
      `checkd(nq[1].size(), `BOUND == 3 ? 4 : 2);
      `checkd(nq[1][1], 42);
    end
    if (cyc == 0) begin
      q = '{11, 12, 13, 14};
      nq = '{'{31}, '{41, 42, 43, 44}, '{51, 52, 53, 54}, '{61, 62, 63, 64}};
    end
    else if (cyc == 99) begin
      `checkd(q.size(), `BOUND == 3 ? 4 : 2);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
