// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Assignments to a concatenation of elements of queues, and of dynamic and associative arrays, at
// indices with side effects, that are evaluated once, from left to right
module t;
  int q[$];
  int dyn[];
  int dyn2[][];
  int elems[$];
  int assoc[int];
  int names[string];
  string keys[$];
  int fixed[4];
  int x;

  task automatic start;
    q = '{1, 2, 3};
    keys = '{"a", "b"};
    dyn = '{0, 0, 0, 0};
    elems = '{0, 0, 0, 0};
    fixed = '{0, 0, 0, 0};
    dyn2 = new[4];
    foreach (dyn2[i]) dyn2[i] = '{0, 0, 0, 0};
    assoc.delete();
    x = 0;
  endtask

  initial begin
    start();
    {dyn[q.pop_front()], x} = {32'd4, 32'd5};
    `checkd(dyn[1], 4);
    `checkd(x, 5);
    `checkd(q.size(), 2);
    start();
    {dyn2[q.pop_front()][q.pop_front()], x} = {32'd4, 32'd5};
    `checkd(dyn2[1][2], 4);
    `checkd(x, 5);
    start();
    {dyn[q.pop_front()], fixed[q.pop_front()]} = {32'd4, 32'd5};
    `checkd(dyn[1], 4);
    `checkd(fixed[2], 5);
    start();
    {{assoc[q.pop_front()], x}, elems[q.pop_front()]} = {32'd4, 32'd5, 32'd6};
    `checkd(assoc[1], 4);
    `checkd(x, 5);
    `checkd(elems[2], 6);
    `checkd(q.size(), 1);
    start();
    {names[keys.pop_front()], x} = {32'd4, 32'd5};
    `checkd(names["a"], 4);
    `checkd(keys.size(), 1);
    start();
    {dyn[q.pop_front()][7:0], fixed[q.pop_front()][3:0]} = 12'h123;
    `checkd(dyn[1], 'h12);
    `checkd(fixed[2], 'h3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
