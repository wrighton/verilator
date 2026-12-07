// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An automatic event is a new event on each entry of its scope; with T_SHARED, also when another
// variable refers to the event of a previous entry
module t;
  // Events, arrays and structs of events and typedef'd events of a task called repeatedly
  typedef struct {
    event e;
    int k;
  } pair_t;
  typedef event ev_t;
  int n_scalar = 0;
  int n_array = 0;
  int n_struct = 0;
  int n_typed = 0;
  task automatic fire_all();
    event e;
    event ea[3:1];
    pair_t s;
    ev_t te;
    if (!e.triggered) n_scalar += 1;
    if (!ea[2].triggered) n_array += 1;
    if (!s.e.triggered) n_struct += 1;
    if (!te.triggered) n_typed += 1;
    ->e; ->ea[2]; ->s.e; ->te;
  endtask
  initial begin
    repeat (3) fire_all();
    `checkd(n_scalar, 3);
    `checkd(n_array, 3);
    `checkd(n_struct, 3);
    `checkd(n_typed, 3);
  end

  // Events fired first on each entry
  int n_first = 0;
  task automatic fire_first();
    event e1, e2;
    ->e1; ->e2;
    if (e1.triggered && e2.triggered) n_first += 1;
  endtask
  initial begin
    repeat (3) fire_first();
    `checkd(n_first, 3);
  end

  // An event of a loop body
  initial begin
    int n_block;
    n_block = 0;
    for (int i = 0; i < 3; i++) begin
      automatic event be;
      if (!be.triggered) n_block += 1;
      ->be;
    end
    `checkd(n_block, 3);
  end

`ifdef T_SHARED
  // An event as a later member of a struct, in an array indexed by a variable
  typedef struct {
    int k;
    event e;
  } late_t;
  int late_idx = 1;
  int n_late = 0;
  task automatic fire_late();
    late_t la[2];
    if (!la[late_idx].e.triggered) n_late += 1;
    ->la[late_idx].e;
  endtask
  initial begin
    repeat (3) fire_late();
    `checkd(n_late, 3);
  end

  class Holder;
    event saved;
  endclass

  // The event of the first call, shared by assignment, stays triggered
  Holder assign_h = new;
  int n_assign = 0;
  task automatic share_assign(bit first);
    event e;
    if (!e.triggered) n_assign += 1;
    if (first) begin
      assign_h.saved = e;
      ->e;
    end
  endtask
  initial begin
    for (int i = 0; i < 2; i++) share_assign(i == 0);
    `checkd(n_assign, 2);
    `checkd(assign_h.saved.triggered, 1);
  end

  // The event of the first call, shared by a by-value argument, stays triggered
  Holder arg_h = new;
  int n_arg = 0;
  function automatic void keep(event x);
    arg_h.saved = x;
  endfunction
  task automatic share_arg(bit first);
    event e;
    if (!e.triggered) n_arg += 1;
    if (first) begin
      keep(e);
      ->e;
    end
  endtask
  initial begin
    for (int i = 0; i < 2; i++) share_arg(i == 0);
    `checkd(n_arg, 2);
    `checkd(arg_h.saved.triggered, 1);
  end

  // The event of the first call, shared and fired first, is not fired by the next call
  Holder fire_first_h = new;
  task automatic share_fire_first(bit first);
    event e;
    ->e;
    if (first) fire_first_h.saved = e;
  endtask
  initial begin
    for (int i = 0; i < 2; i++) begin
      if (i == 1) #1;
      share_fire_first(i == 0);
    end
    `checkd(fire_first_h.saved.triggered, 0);
  end

  // The process forked in the first call keeps its event while the second call runs
  event go;
  event done;
  int n_fork = 0;
  int n_kept = 0;
  task automatic share_fork(bit first);
    event e;
    if (!e.triggered) n_fork += 1;
    if (first) begin
      fork
        begin
          ->e; ->go;
          @done;
          if (e.triggered) n_kept += 1;
        end
      join_none
    end
  endtask
  initial begin
    for (int i = 0; i < 2; i++) begin
      share_fork(i == 0);
      if (i == 0) @go;
    end
    ->done;
    #1;
    `checkd(n_fork, 2);
    `checkd(n_kept, 1);
  end
`endif

  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
