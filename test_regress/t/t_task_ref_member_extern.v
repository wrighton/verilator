// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A task given a member of an object, or an element of one, as a reference argument, that
// reads variables outside it, a static class member or a package variable, also through a
// task it calls; and one that suspends, its reference still bound to the location at the call
// (IEEE 1800-2023 13.5.2)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Elem;
  int v;
endclass

class Sub;
  Elem items[];
  int nums[];
endclass

class Cfg;
  Sub sub;
  Sub subs[2];
  function new;
    sub = new;
    foreach (subs[i]) subs[i] = new;
  endfunction
endclass

class Registry;
  static int insts[$];
  static function int count();
    return insts.size();
  endfunction
endclass

package pkg;
  int base = 100;

  task automatic fill_nums(ref int nums[], input int n);
    nums = new[n];
    foreach (nums[i]) nums[i] = base + Registry::insts[0] + i;
  endtask

  task automatic init_items(ref Elem items[], ref int nums[], input int n);
    items = new[n];
    foreach (items[i]) begin
      items[i] = new;
      items[i].v = i + Registry::count();
    end
    fill_nums(nums, n);
  endtask

  task automatic delayed_size(ref int nums[], output int size);
    #1;
    size = nums.size();
  endtask

  // Suspends in the task it calls
  task automatic wrapped_size(ref int nums[], output int size);
    delayed_size(nums, size);
  endtask

  task automatic delayed_set(ref int x, input int v);
    #1;
    x = v;
  endtask

  event go;

  // Suspends, then reallocates the array and reads a static class member
  task automatic delayed_fill(ref int nums[], input int v);
    #1;
    nums = new[Registry::count()];
    nums[0] = v;
  endtask

  // Suspends in a fork branch writing the reference
  task automatic fork_add(ref int a, input int k);
    fork
      begin
        repeat (k + 1) #1;
        a = a + 100 * (k + 1) + Registry::count() - 2;
      end
    join
  endtask

  // Suspends, then writes an element of the array, the array being resized meanwhile
  task automatic delayed_set1(ref int nums[], input int v);
    #1;
    nums[1] = v + Registry::count();
  endtask

  // Suspends, then reads a static class member, given a member through two handles
  task automatic delayed_init(ref Elem items[], ref int nums[], input int n);
    @go;
    #1;
    items = new[n + Registry::count()];
    fill_nums(nums, n);
  endtask
endpackage

// A call site of a suspending task, run by calls of this method at the same time
class Runner;
  static task run(Cfg cfg, int k);
    pkg::delayed_fill(cfg.subs[k].nums, 30 + k);
  endtask
endclass

module t;
  int arr[4];

  // A call site of a suspending task, run by calls of this task at the same time
  task automatic mod_run(Cfg cfg, int k);
    pkg::delayed_fill(cfg.subs[k].nums, 40 + k);
  endtask
  initial begin
    automatic Cfg cfg = new;
    automatic Sub old;
    int size;
    Registry::insts.push_back(10);
    Registry::insts.push_back(20);

    pkg::init_items(cfg.sub.items, cfg.sub.nums, 3);
    `checkd(cfg.sub.items.size(), 3);
    `checkd(cfg.sub.items[2].v, 4);
    `checkd(cfg.sub.nums.size(), 3);
    `checkd(cfg.sub.nums[1], 111);

    pkg::base = 200;
    pkg::init_items(cfg.subs[1].items, cfg.subs[1].nums, 2);
    `checkd(cfg.subs[1].items[1].v, 3);
    `checkd(cfg.subs[1].nums[0], 210);
    `checkd(cfg.subs[0].items.size(), 0);

    pkg::delayed_size(cfg.subs[1].nums, size);
    `checkd(size, 2);
    pkg::wrapped_size(cfg.sub.nums, size);
    `checkd(size, 3);
    `checkd($time, 2);

    // Each process writes the element of its own index
    for (int k = 0; k < 3; k++) begin
      fork
        automatic int j = k;
        pkg::delayed_set(arr[j], 10 + j);
      join_none
    end
    #2;
    `checkd(arr[0], 10);
    `checkd(arr[1], 11);
    `checkd(arr[2], 12);
    `checkd(arr[3], 0);

    // The object at the call, though the handle changes meanwhile
    old = cfg.sub;
    fork
      pkg::delayed_set(cfg.sub.nums[1], 77);
      cfg.sub = new;
    join
    `checkd(old.nums[1], 77);
    `checkd(cfg.sub.nums.size(), 0);

    fork
      pkg::delayed_init(cfg.subs[0].items, cfg.sub.nums, 2);
      begin
        #1;
        ->pkg::go;
      end
    join
    `checkd(cfg.subs[0].items.size(), 4);
    `checkd(cfg.sub.nums.size(), 2);
    `checkd(cfg.sub.nums[1], 211);

    // The array of the object at the call, though the handle changes while the task suspends
    old = cfg.sub;
    fork
      pkg::delayed_fill(cfg.sub.nums, 5);
      cfg.sub = new;
    join
    `checkd(old.nums.size(), 2);
    `checkd(old.nums[0], 5);
    `checkd(cfg.sub.nums.size(), 0);

    // The array variable, though it is resized while the task suspends
    cfg.sub.nums = new[2];
    fork
      pkg::delayed_set1(cfg.sub.nums, 7);
      cfg.sub.nums = new[4] (cfg.sub.nums);
    join
    `checkd(cfg.sub.nums.size(), 4);
    `checkd(cfg.sub.nums[1], 9);

    // Concurrent calls, each with its own reference
    fork
      pkg::delayed_fill(cfg.subs[0].nums, 11);
      pkg::delayed_fill(cfg.subs[1].nums, 12);
    join
    `checkd(cfg.subs[0].nums[0], 11);
    `checkd(cfg.subs[1].nums[0], 12);
    `checkd(cfg.subs[1].nums.size(), 2);

    // Calls of the same method or task suspended at the same time, each with its own reference
    fork
      Runner::run(cfg, 0);
      Runner::run(cfg, 1);
    join
    `checkd(cfg.subs[0].nums[0], 30);
    `checkd(cfg.subs[1].nums[0], 31);
    for (int k = 0; k < 2; k++) begin
      fork
        automatic int j = k;
        mod_run(cfg, j);
      join_none
    end
    wait fork;
    `checkd(cfg.subs[0].nums[0], 40);
    `checkd(cfg.subs[1].nums[0], 41);
    for (int k = 0; k < 2; k++) begin
      fork
        automatic int j = k;
        pkg::delayed_fill(cfg.subs[j].nums, 50 + j);
      join_none
    end
    wait fork;
    `checkd(cfg.subs[0].nums[0], 50);
    `checkd(cfg.subs[1].nums[0], 51);
    cfg.sub.items = new[3];
    foreach (cfg.sub.items[i]) cfg.sub.items[i] = new;
    for (int k = 0; k < 3; k++) begin
      fork
        automatic int j = k;
        pkg::fork_add(cfg.sub.items[j].v, j);
      join_none
    end
    wait fork;
    `checkd(cfg.sub.items[0].v, 100);
    `checkd(cfg.sub.items[1].v, 200);
    `checkd(cfg.sub.items[2].v, 300);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
