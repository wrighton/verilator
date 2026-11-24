// DESCRIPTION: Verilator: force RHS element selected by a computed index, of a large array
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A force selecting an element of a large array by an index it computes with a call is evaluated
// again when that element changes (IEEE 1800-2023 10.6.2), not when other elements are written,
// before the force is executed or after its release

module t #(
    parameter int N = 4096
);
  int arr[N];
  int i = 3;
  int dst;
  int calls = 0;
  function automatic int f(int x);
    ++calls;
    return x;
  endfunction

  // Write elements other than arr[i], one per time step
  task automatic write_others(int count);
    for (int s = 0; s < count; ++s) begin
      arr[4+(s*7)%(N-4)] = s;
      #1;
    end
  endtask

  initial begin
    write_others(1000);
    `checkd(calls, 0);
    force dst = arr[f(i)];
    #1;
    `checkd(calls, 1);
    write_others(2000);
    `checkd(calls, 1);
    arr[3] = 5;
    #1;
    `checkd(dst, 5);
    `checkd(calls, 2);
    release dst;
    write_others(1000);
    arr[3] = 6;
    #1;
    `checkd(calls, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
