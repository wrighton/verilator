// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The automatic variables of calls inlined into a function are allocated for each call of the
// function (IEEE 1800-2023 6.21), also when it recurses or is called again while it waits:
// a cycle of tasks each calling the next twice, through the recursive task waiting a time unit,
// whose body is large enough to be outlined, and a non-inlined task waiting in an inlined call,
// called from two processes at once.
module t;
  // A cycle of nine tasks, the first waiting
  task automatic a0(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a1(n - 1, r1);
      a1(n - 2, r2);
      r = r1 + r2 + 1;
    end
    #1;
  endtask
  task automatic a1(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a2(n - 1, r1);
      a2(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic a2(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a3(n - 1, r1);
      a3(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic a3(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a4(n - 1, r1);
      a4(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic a4(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a5(n - 1, r1);
      a5(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic a5(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a6(n - 1, r1);
      a6(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic a6(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a7(n - 1, r1);
      a7(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic a7(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a8(n - 1, r1);
      a8(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic a8(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      a0(n - 1, r1);
      a0(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  // A cycle of ten tasks, the fifth waiting
  task automatic b0(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b1(n - 1, r1);
      b1(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic b1(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b2(n - 1, r1);
      b2(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic b2(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b3(n - 1, r1);
      b3(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic b3(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b4(n - 1, r1);
      b4(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic b4(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b5(n - 1, r1);
      b5(n - 2, r2);
      r = r1 + r2 + 1;
    end
    #1;
  endtask
  task automatic b5(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b6(n - 1, r1);
      b6(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic b6(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b7(n - 1, r1);
      b7(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic b7(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b8(n - 1, r1);
      b8(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic b8(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b9(n - 1, r1);
      b9(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic b9(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      b0(n - 1, r1);
      b0(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  // A non-inlined task whose inlined call holds a variable while it waits
  task automatic hold(input int v, output int r);
    int x;
    x = v;
    #2;
    r = x;
  endtask
  task automatic held(input int v, output int r);
    /*verilator no_inline_task*/
    hold(v, r);
  endtask

  // Model
  function automatic int f(int n);
    int a, b, c;
    if (n <= 0) return n;
    a = -1;
    b = 0;
    for (int k = 1; k <= n; ++k) begin
      c = b + a + 1;
      a = b;
      b = c;
    end
    return b;
  endfunction

  int r_first, r_second;
  initial begin
    int r;
    for (int n = 0; n <= 16; ++n) begin
      a0(n, r);
      `checkd(r, f(n));
      b0(n, r);
      `checkd(r, f(n));
    end
    `checkd(f(16), 1596);
    fork
      held(1, r_first);
      begin
        #1;
        held(2, r_second);
      end
    join
    `checkd(r_first, 1);
    `checkd(r_second, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
