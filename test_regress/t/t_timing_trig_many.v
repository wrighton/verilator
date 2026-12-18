// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  localparam int N = 131;
  logic [N-1:0] clk = '0;
  int hits[N];

  // A process waiting on each of many clocks, each a trigger of its own
  for (genvar i = 0; i < N; ++i) begin : g
    initial forever @(posedge clk[i]) hits[i] += i + 1;
  end

  initial begin
    for (int i = 0; i < N; ++i) begin
      #1 clk[i] = 1;
      if (i % 3 == 0) begin
        #1 clk[i] = 0;
        #1 clk[i] = 1;
      end
    end
    #1;
    for (int i = 0; i < N; ++i) `checkd(hits[i], (i % 3 == 0 ? 2 : 1) * (i + 1));
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
