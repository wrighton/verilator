// DESCRIPTION: Verilator: Verilog Test module
//
// Nonblocking event triggers whose delay calls a function, which is evaluated once, when the
// statement runs (IEEE 1800-2023 15.5.1, 9.4.5)
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Automatic variables of tasks and functions inlined into class methods, larger than
// --localize-max-size, so with storage from a pool: each call has its own, reset (IEEE
// 1800-2023 6.21), however the call ends

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  event ev[3];
  event one;
  int calls = 0;
  int fired[3] = '{-1, -1, -1};
  int fired_one = -1;
  int base = 1;
  int dq[$] = '{4, 1};

  for (genvar i = 0; i < 3; ++i) always @(ev[i]) fired[i] = int'($time);
  always @(one) fired_one = int'($time);

  function automatic int later(int x);
    ++calls;
    return base + x;
  endfunction

  class Cls;
    int m = 2;
    function int next();
      ++calls;
      ++m;
      return m;
    endfunction
    task go(int i);
      ->> #(next()) ev[i];
    endtask
  endclass

  Cls c;

  initial begin
    c = new;
    // In the delay, with a constant index
    ->> #(later(1)) ev[1];
    base = 9;
    `checkd(calls, 1);
    #1;
    `checkd(fired[1], -1);
    #2;
    `checkd(fired[1], 2);
    // In the delay and the index
    base = 0;
    ->> #(later(2)) ev[later(2)];
    `checkd(calls, 3);
    #3;
    `checkd(fired[2], 5);
    // Not an array, twice at once
    ->> #(later(1)) one;
    #2;
    `checkd(fired_one, 7);
    // Another expression with a side effect
    ->> #(dq.pop_front()) one;
    `checkd(dq.size(), 1);
    #5;
    `checkd(fired_one, 12);
    // In a class method, which returns before
    c.go(0);
    `checkd(c.m, 3);
    #4;
    `checkd(fired[0], 16);
    `checkd(calls, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
