// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The values of an associative map() result, chosen by a conditional or not, or of an
// associative array variable, spliced into a queue are taken without building another
// associative array (IEEE 1800-2023 10.10), so the peak memory grows by little more than the
// queue made. Each run splices one of them, as selected by a plusarg.
module t;
  import "DPI-C" function longint maxrss_kb();

  localparam int N = 200000;
  // Six times the size of the values, well below that of an associative array of N entries
  localparam longint BOUND_KB = 6 * N * 4 / 1024;

  int a[int];
  bit [31:0] av[int];
  int q[$];
  bit sel;
  longint start;
  longint growth;

  initial begin
    for (int i = 0; i < N; ++i) begin
      a[i*3] = i;
      av[i*3] = i;
    end
    sel = !$test$plusargs("else");
    start = maxrss_kb();
    if ($test$plusargs("direct")) begin
      q = {0, a.map with (item + 1)};
      growth = maxrss_kb() - start;
      `checkd(q[N], N);
    end
    else if ($test$plusargs("cond")) begin
      q = {0, (sel ? (a.map with (item + 1)) : (a.map with (item + 2)))};
      growth = maxrss_kb() - start;
      `checkd(q[N], sel ? N : N + 1);
    end
    else begin
      q = {0, av};
      growth = maxrss_kb() - start;
      `checkd(q[N], N - 1);
    end
    `checkd(q.size(), N + 1);
    if (growth > BOUND_KB) begin
      $fatal(1, "Peak memory grew by %0d KB, more than %0d KB", growth, BOUND_KB);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
