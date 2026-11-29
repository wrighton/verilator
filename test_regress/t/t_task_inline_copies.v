// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A cycle of tasks and a chain of tasks, each calling the next twice, are inlined into each
// other only up to a size, past which a task called more than once is called as a function,
// with the same results and timing.
module t;
  // A cycle of tasks, each calling the next twice; the first waits a time unit
  task automatic ring0(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      ring1(n - 1, r1);
      ring1(n - 2, r2);
      r = r1 + r2 + 1;
    end
    #1;
  endtask
  task automatic ring1(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      ring2(n - 1, r1);
      ring2(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
  task automatic ring2(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      ring0(n - 1, r1);
      ring0(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask

  // A chain of tasks, each calling the next twice; the last waits a time unit
  task automatic chain0(input int n, output int r);
    int r1, r2;
    r = n;
    if (n > 0) begin
      chain1(n - 1, r1);
      chain1(n - 2, r2);
      r = r1 + r2 + 1;
    end
  endtask
`define CHAIN(cur, nxt) \
  task automatic cur(input int n, output int r); \
    int r1, r2; \
    r = n; \
    if (n > 0) begin \
      nxt(n - 1, r1); \
      nxt(n - 2, r2); \
      r = r1 + r2 + 1; \
    end \
  endtask
  `CHAIN(chain1, chain2)
  `CHAIN(chain2, chain3)
  `CHAIN(chain3, chain4)
  `CHAIN(chain4, chain5)
  `CHAIN(chain5, chain6)
  `CHAIN(chain6, chain7)
  `CHAIN(chain7, chain8)
  `CHAIN(chain8, chain9)
  `CHAIN(chain9, chain10)
  `CHAIN(chain10, chain11)
  task automatic chain11(input int n, output int r);
    r = n;
    #1;
  endtask

  // Small tasks called several times stay inlined
  task automatic small_inc(inout int v);
    v = v + 1;
  endtask
  task automatic small_twice(inout int v);
    small_inc(v);
    small_inc(v);
  endtask

  // Models
  function automatic int f(int n);
    return n <= 0 ? n : f(n - 1) + f(n - 2) + 1;
  endfunction
  // Calls of the task waiting, from task 'which' of 'size' tasks, the waiting one being 'waits',
  // the next one called only if 'ring' or not the last
  function automatic int waits(int which, int n, int size, int waiting, bit ring);
    int calls = which == waiting ? 1 : 0;
    if (n > 0 && (ring || which + 1 < size)) begin
      calls += waits((which + 1) % size, n - 1, size, waiting, ring);
      calls += waits((which + 1) % size, n - 2, size, waiting, ring);
    end
    return calls;
  endfunction
  function automatic int chainf(int which, int n);
    if (which == 11 || n <= 0) return n;
    return chainf(which + 1, n - 1) + chainf(which + 1, n - 2) + 1;
  endfunction

  initial begin
    int r, v;
    time start;
    for (int n = 0; n < 9; ++n) begin
      start = $time;
      ring0(n, r);
      `checkd(r, f(n));
      `checkd(int'($time - start), waits(0, n, 3, 0, 1'b1));
    end
    for (int n = 9; n < 14; ++n) begin
      start = $time;
      chain0(n, r);
      `checkd(r, chainf(0, n));
      `checkd(int'($time - start), waits(0, n, 12, 11, 1'b0));
    end
    v = 0;
    small_twice(v);
    small_twice(v);
    `checkd(v, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
