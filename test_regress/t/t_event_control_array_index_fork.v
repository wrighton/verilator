// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Event controls of forked processes on an element of an array of events selected by a variable
// index wake once for each trigger of that element, and not for triggers of the other elements

module t;
  // An automatic index in a forked process
  event evs_fork[2];
  int n_fork = 0;
  initial begin
    fork
      automatic int j = 1;
      forever @(evs_fork[j]) n_fork += 1;
    join_none
  end
  initial begin
    for (int k = 0; k < 6; ++k) begin
      #1;
      ->evs_fork[k%2];
    end
    #1 `checkd(n_fork, 3);
  end

  // A process forked for each index
  localparam int N = 4;
  event evs_loop[N];
  int n_loop[N];
  initial begin
    for (int i = 0; i < N; ++i) begin
      fork
        automatic int j = i;
        forever @(evs_loop[j]) n_loop[j] += 1;
      join_none
    end
  end
  initial begin
    for (int k = 0; k < 2 * N; ++k) begin
      #1;
      ->evs_loop[k%N];
    end
    #1;
    for (int k = 0; k < N; ++k) `checkd(n_loop[k], 2);
  end

  initial begin
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
