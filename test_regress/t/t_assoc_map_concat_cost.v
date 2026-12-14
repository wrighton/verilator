// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The values of an associative array, or of its map() result, spliced into a queue are taken
// without building another associative array, so they cost about as much as those of a queue
// (IEEE 1800-2023 10.10)
module t;
  import "DPI-C" function longint now_us();

  localparam int N = 20000;
  localparam int REPS = 200;

  int a[int];
  bit [31:0] av[int];
  int qa[$];
  bit [31:0] qv[$];
  int q[$];
  longint start;
  longint queueMap;
  longint assocMap;
  longint queueVar;
  longint assocVar;

  initial begin
    for (int i = 0; i < N; ++i) begin
      a[i*3] = i;
      av[i*3] = i;
      qa.push_back(i);
      qv.push_back(i);
    end
    start = now_us();
    for (int r = 0; r < REPS; ++r) q = {qa.map with (item + 1)};
    queueMap = now_us() - start;
    `checkd(q[N-1], N);
    start = now_us();
    for (int r = 0; r < REPS; ++r) q = {a.map with (item + 1)};
    assocMap = now_us() - start;
    `checkd(q[N-1], N);
    start = now_us();
    for (int r = 0; r < REPS; ++r) q = {qv};
    queueVar = now_us() - start;
    `checkd(q[N-1], N - 1);
    start = now_us();
    for (int r = 0; r < REPS; ++r) q = {av};
    assocVar = now_us() - start;
    `checkd(q[N-1], N - 1);
    // A generous bound, as another associative array costs several times as much
    if (assocMap > 3 * queueMap + 20000) begin
      $fatal(1, "Associative map() splice took %0d us, queue %0d us", assocMap, queueMap);
    end
    if (assocVar > 3 * queueVar + 20000) begin
      $fatal(1, "Associative array splice took %0d us, queue %0d us", assocVar, queueVar);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
