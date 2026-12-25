// DESCRIPTION: Verilator: Verilog Test module
//
// Nonblocking event triggers and assignments in class methods, whose index can be out of range,
// so they use a temporary, after the method may have returned (IEEE 1800-2023 15.5.1, 10.4.2)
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
  event go;
  int hits[3];
  int arr[5];

  for (genvar i = 0; i < 3; ++i) always @(ev[i]) hits[i]++;

  class Cls;
    task fire(int i);
      ->> #1 ev[i];
    endtask
    function void fire_now(int i);
      ->> ev[i];
    endfunction
    task fire_event(int i);
      ->> @(go) ev[i];
    endtask
    static task fire_static(int i);
      ->> #1 ev[i];
    endtask
    task fire_fork(int i);
      fork
        begin
          automatic int k = i;
          #1->>#1 ev[k];
        end
      join_none
    endtask
    task assign_later(int i, int v);
      arr[i] <= #1 v;
    endtask
    static task assign_static(int i, int v);
      arr[i] <= #1 v;
    endtask
  endclass

  Cls c;

  initial begin
    c = new;
    c.fire(1);
    c.fire(7);
    #2;
    `checkd(hits[1], 1);
    c.fire_now(1);
    c.fire_now(-1);
    #1;
    `checkd(hits[1], 2);
    c.fire_event(2);
    c.fire_event(7);
    #1->go;
    #1;
    `checkd(hits[2], 1);
    Cls::fire_static(2);
    Cls::fire_static(11);
    #2;
    `checkd(hits[2], 2);
    c.fire_fork(0);
    c.fire_fork(3);
    #3;
    `checkd(hits[0], 1);
    `checkd(hits[1], 2);
    `checkd(hits[2], 2);
    c.assign_later(3, 30);
    c.assign_later(6, 60);
    Cls::assign_static(4, 40);
    Cls::assign_static(5, 50);
    #2;
    `checkd(arr[3], 30);
    `checkd(arr[4], 40);
    `checkd(arr[0], 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
