// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Blocking writers reached through task calls ('always @*' reading 'h' inside the task, and
// 'always @(x1, b1)' writing all of 'v'), and nonblocking writes of v[4] and v[5] from the
// testbench through a function and a task. Changing 'b1' runs only the second writer; changing
// 'h' runs neither (IEEE 1800-2023 9.4.2.2), so v = (b1[7:0] ^ 99) with the NBAs applied.
module t;
  logic [7:0] v = 8'h42;
  logic [7:0] h = 8'hf7;
  logic [15:0] b0 = 16'h0b47;
  logic [15:0] b1 = 16'h4edb;
  logic [7:0] x1 = 8'h0c;

  task bt0(input logic [0:0] x);
    v[0] = x ^ h[0];
  endtask
  task automatic bt1(input logic [7:0] x);
    v = x ^ 8'h99;
  endtask
  function automatic void nf50(input logic [0:0] x);
    v[4] <= x ^ 1'b1;
  endfunction
  task automatic nt51(input logic [0:0] x);
    v[5] <= x;
  endtask

  always @(*) bt0(b0[0]);
  always @(x1, b1) bt1(b1[7:0]);

  initial begin
    #1;
    if (v !== 8'h42) $fatal(1, "init: got %h, expected 42", v);
    #0;
    nf50(1'b0);
    b1 = 16'h6be4;
    nt51(1'b0);
    h = 8'h6d;
    #1;
    if (v !== 8'h5d) $fatal(1, "step 1: got %h, expected 5d", v);
    $info("PASSED");
    $finish;
  end
endmodule
