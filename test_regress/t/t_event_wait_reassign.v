// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Holder;
  event e;
endclass

// Assigning an event variable affects only waits started after the assignment: a process
// already waiting is not woken by the event assigned (IEEE 1800-2023 15.5.5.1)
class Foo;
  event e;
  event f;
  event g;
  event h;
  event fallback;
  event evs[2];
  event by_key[int];
  event queued[$];
  Holder holder;
  int index = 0;
  int e_wakes = 0;
  int again_wakes = 0;
  int index_wakes = 0;
  int key_wakes = 0;
  int other_key_wakes = 0;
  int queued_wakes = 0;
  int holder_wakes = 0;
  int or_wakes = 0;
  int out_of_range_wakes = 0;

  task automatic wait_on_e();
    @(e);
    ++e_wakes;
  endtask

  task automatic wait_on_e_again();
    @(e);
    ++again_wakes;
  endtask

  task automatic wait_on_e_or_h();
    @(e or h);
    ++or_wakes;
  endtask

  task automatic wait_on_index();
    @(evs[index]);
    ++index_wakes;
  endtask

  task automatic wait_on_key();
    @(by_key[3]);
    ++key_wakes;
  endtask

  task automatic wait_on_other_key();
    @(by_key[4]);
    ++other_key_wakes;
  endtask

  task automatic wait_on_queued();
    @(queued[0]);
    ++queued_wakes;
  endtask

  task automatic wait_on_holder();
    @(holder.e);
    ++holder_wakes;
  endtask

`ifdef VERILATOR
  /* verilator lint_off SELRANGE */
  task automatic wait_on_out_of_range();
    @(evs[3] or fallback);
    ++out_of_range_wakes;
  endtask
  /* verilator lint_on SELRANGE */
`endif

  // Likewise for an automatic variable of a process, waited on by a process it forks
  task automatic check_local();
    event local_e;
    int local_wakes;
    local_wakes = 0;
    local_e = f;
    fork
      begin
        @(local_e);
        ++local_wakes;
      end
    join_none
    #1 local_e = g;
    #1 ->g;
    #1 `checkd(local_wakes, 0);
    fork
      begin
        @(local_e);
        ++local_wakes;
      end
    join_none
    #1 ->g;
    #1 `checkd(local_wakes, 1);
  endtask

  task check();
    e = f;
    fork
      wait_on_e();
    join_none
    #1 e = g;
    #1 ->g;
    #1 `checkd(e_wakes, 0);
    // A wait started after the assignment waits on the event assigned
    fork
      wait_on_e();
    join_none
    #1 ->g;
    #1 `checkd(e_wakes, 1);
    // Likewise for another wait on the same variable
    e = f;
    fork
      wait_on_e_again();
    join_none
    #1 e = g;
    #1 ->g;
    #1 `checkd(again_wakes, 0);
    fork
      wait_on_e_again();
    join_none
    #1 ->g;
    #1 `checkd(again_wakes, 1);
    // Likewise for a wait on the variable combined with another event
    e = f;
    fork
      wait_on_e_or_h();
    join_none
    #1 e = g;
    #1 ->g;
    #1 `checkd(or_wakes, 0);
    fork
      wait_on_e_or_h();
    join_none
    #1 ->g;
    #1 `checkd(or_wakes, 1);
    check_local();
    // A wait on an element of an array is woken by the element at the index when triggered
    fork
      wait_on_index();
    join_none
    #1 index = 1;
    #1 ->evs[1];
    #1 `checkd(index_wakes, 1);
`ifdef VERILATOR
    // Likewise for an element of an associative array or a queue not made yet, which reads as
    // null, so waiting on it is undefined (IEEE 1800-2023 15.5.5.2)
    fork
      wait_on_key();
      wait_on_other_key();
      wait_on_queued();
    join_none
    #1 ->by_key[3];
    queued.push_back(h);
    ->queued[0];
    by_key[7] = by_key[9];
    ->by_key[7];
    #1 `checkd(key_wakes, 1);
    `checkd(other_key_wakes, 0);
    `checkd(queued_wakes, 1);
`endif
    // An event reached through a class handle is read through it, even if null at first
    fork
      wait_on_holder();
    join_none
    #1 holder = new;
    ->holder.e;
    #1 `checkd(holder_wakes, 1);
`ifdef VERILATOR
    // An element at an index out of range, though lowered to one in range, is read when
    // triggered, so is not woken by an event that element held when the wait started
    evs[0] = f;
    evs[1] = f;
    fork
      wait_on_out_of_range();
    join_none
    #1 evs[0] = g;
    evs[1] = g;
    #1 ->f;
    #1 `checkd(out_of_range_wakes, 0);
    ->fallback;
    #1 `checkd(out_of_range_wakes, 1);
`endif
  endtask
endclass

module t;
  initial begin
    Foo foo;
    foo = new;
    foo.check();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
