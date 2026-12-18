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
    initial forever @(posedge clk[i]) hits[i] += 1;
  end

  // A process waiting on two of them, in words of the triggers far apart
  int either = 0;
  initial forever @(posedge clk[N-1] or posedge clk[0]) either += 1;

  int kicked = 0;
  initial begin
    // Each clock rises a number of times of its own, so each process is told by its count
    for (int i = 0; i < N; ++i) begin
      repeat (i + 1) begin
        #1 clk[i] = 1;
        #1 clk[i] = 0;
      end
    end
    #1;
    for (int i = 0; i < N; ++i) `checkd(hits[i], i + 1);
    `checkd(either, N + 1);
    // An edge made just before waiting on it wakes only the processes already waiting
    fork
      #2 clk[N-2] = 1;
    join_none
    clk[0] = 1;
    @(posedge clk[0] or posedge clk[N-2]);
    kicked = int'($time);
    // After the processes woken there, in any order (IEEE 1800-2023 4.7)
    #1;
    `checkd(hits[0], 2);
    `checkd(either, N + 2);
    `checkd(hits[N-2], N);
    `checkd(kicked, (N * (N + 1)) + 1 + 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
