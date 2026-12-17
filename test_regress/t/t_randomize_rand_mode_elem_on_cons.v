// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// rand_mode(1) of an element after rand_mode(0) of its whole array, with
// constraints (IEEE 1800-2023 18.8), and randomize() naming the array (18.11)

class Solved;
  rand bit [7:0] f[3];
  rand bit [7:0] q[$];
  constraint c_f {
    f[0] == 8'd10;
    f[1] == 8'd11;
  }
  constraint c_q {foreach (q[i]) q[i] > 8'd100;}
  function new();
    q = '{0, 0};
  endfunction
  function int self_args();
    return randomize(f);
  endfunction
endclass

module t;
  Solved s;
  int ok;

  initial begin
    // Inactive elements are state, active ones are solved
    s = new;
    s.f = '{8'd1, 8'd2, 8'd3};
    s.f.rand_mode(0);
    s.f[0].rand_mode(1);
    // f[1] == 2 violates c_f
    `checkd(s.randomize(), 0);
    `checkd(s.f[1], 2);
    s.f[1].rand_mode(1);
    `checkd(s.randomize(), 1);
    `checkd(s.f[0], 10);
    `checkd(s.f[1], 11);
    `checkd(s.f[2], 3);
    s.q = '{8'd1, 8'd200};
    s.q.rand_mode(0);
    s.q[1].rand_mode(1);
    // q[0] == 1 violates c_q
    `checkd(s.randomize(), 0);
    s.q[0].rand_mode(1);
    s.q[1].rand_mode(0);
    `checkd(s.randomize(), 1);
    `checkd(s.q[0] > 100, 1);
    `checkd(s.q[1], 200);

    // An array named in randomize() is random as a whole for the call, its
    // element modes then unchanged
    s = new;
    s.f.rand_mode(0);
    s.f[2].rand_mode(1);
    s.q = '{8'd1, 8'd2};
    ok = s.randomize(f);
    `checkd(ok, 0);  // q is state, violating c_q
    s.q = '{8'd101, 8'd102};
    ok = s.randomize(f);
    `checkd(ok, 1);
    `checkd(s.f[0], 10);
    `checkd(s.f[1], 11);
    `checkd(s.f[0].rand_mode(), 0);
    `checkd(s.f[1].rand_mode(), 0);
    `checkd(s.f[2].rand_mode(), 1);
    // Also of elements turned off one by one
    s = new;
    s.q = '{8'd101, 8'd102};
    s.f[0].rand_mode(0);
    s.f[1].rand_mode(0);
    s.f[0] = 8'd1;
    `checkd(s.randomize(), 0);
    ok = s.randomize(f, q);
    `checkd(ok, 1);
    `checkd(s.f[0], 10);
    `checkd(s.f[0].rand_mode(), 0);
    // From a method of the class
    s.f[0] = 8'd1;
    `checkd(s.self_args(), 1);
    `checkd(s.f[0], 10);
    `checkd(s.f[1].rand_mode(), 0);
    `checkd(s.f[2].rand_mode(), 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
