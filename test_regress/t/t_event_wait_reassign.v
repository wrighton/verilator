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
  int idx = 0;
  logic [1:0] two = 0;
  bit flag = 1'b0;
endclass

typedef struct {int idx;} pick_t;

// Assigning an event variable affects only waits started after the assignment: a process
// already waiting is not woken by the event assigned (IEEE 1800-2023 15.5.5.1)
class Foo;
  event e;
  event f;
  event g;
  event h;
  event fallback;
  event evs[2];
  event trio[3];
  event span[3:1];
  event duo[2];
  event quad[4];
  event seven[7];
  event pick_a;
  event pick_b;
  event grid[2][4];
  event by_key[int];
  event queued[$];
  event dyn[];
  Holder holder;
  Holder picker = new;
  Holder nobody;
  Holder nobody_two;
  int lut[3];
  int slot = 1;
  real real_index = 0.0;
  pick_t pick_s;
  int queued_index[$];
  string name = "";
  bit choose = 1'b0;
  bit choose_element = 1'b0;
  int chosen_index = 1;
  int other_index = 2;
  int span_index = 3;
  bit duo_index = 1'b0;
  logic [1:0] quad_index = 2'd1;
  bit [2:0] seven_index = 3'd0;
  bit choose_pair = 1'b0;
  bit choose_far = 1'b1;
  int far_index = 1;
  bit sel_any = 1'b0;
  int sel_index = 0;
  int dyn_index = 0;
  Holder nobody_flag;
  int modulo = 3;
  int index = 0;
  int row = 1;
  int col = 2;
  int e_wakes = 0;
  int again_wakes = 0;
  int index_wakes = 0;
  int element_wakes = 0;
  int computed_wakes = 0;
  int constant_wakes = 0;
  int argument_wakes = 0;
  int argument_computed_wakes = 0;
  int lut_wakes = 0;
  int member_wakes = 0;
  int real_wakes = 0;
  int struct_wakes = 0;
  int queue_index_wakes = 0;
  int null_wakes = 0;
  int string_wakes = 0;
  int forked_wakes = 0;
  int choice_wakes = 0;
  int choice_element_wakes = 0;
  int span_wakes = 0;
  int duo_wakes = 0;
  int quad_wakes = 0;
  int seven_wakes = 0;
  int null_two_wakes = 0;
  int pair_wakes = 0;
  int far_wakes = 0;
  int sel_index_wakes = 0;
  int dyn_wakes = 0;
  int null_flag_wakes = 0;
  int modulo_wakes = 0;
  int nested_wakes = 0;
  int key_wakes = 0;
  int other_key_wakes = 0;
  int queued_wakes = 0;
  int holder_wakes = 0;
  int or_wakes = 0;
  int out_of_range_wakes = 0;
  int moved_out_wakes = 0;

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

  task automatic wait_on_element();
    @(evs[index]);
    ++element_wakes;
  endtask

  task automatic wait_on_computed();
    @(evs[index^1]);
    ++computed_wakes;
  endtask

  task automatic wait_on_constant();
    @(evs[1]);
    ++constant_wakes;
  endtask

  task automatic wait_on_argument(int k);
    @(evs[k]);
    ++argument_wakes;
  endtask

  task automatic wait_on_argument_computed(int k);
    @(evs[k^1]);
    ++argument_computed_wakes;
  endtask

  task automatic wait_on_lut();
    @(trio[lut[slot]]);
    ++lut_wakes;
  endtask

  task automatic wait_on_member();
    @(trio[picker.idx]);
    ++member_wakes;
  endtask

  task automatic wait_on_real();
    @(trio[int'(real_index)]);
    ++real_wakes;
  endtask

  task automatic wait_on_struct();
    @(trio[pick_s.idx]);
    ++struct_wakes;
  endtask

  task automatic wait_on_queue_index();
    @(trio[queued_index[0]]);
    ++queue_index_wakes;
  endtask

  task automatic wait_on_duo();
    @(duo[duo_index]);
    ++duo_wakes;
  endtask

  task automatic wait_on_quad();
    @(quad[quad_index]);
    ++quad_wakes;
  endtask

  task automatic wait_on_seven();
    @(seven[seven_index]);
    ++seven_wakes;
  endtask

  task automatic wait_on_sel_index();
    @(sel_any ? trio[2] : trio[sel_index]);
    ++sel_index_wakes;
  endtask

  task automatic wait_on_dyn();
    @(dyn[dyn_index]);
    ++dyn_wakes;
  endtask

  task automatic wait_on_pair();
    @(choose_pair ? duo[1] : duo[0]);
    ++pair_wakes;
  endtask

`ifdef VERILATOR
  task automatic wait_on_null_two();
    @(quad[nobody_two.two]);
    ++null_two_wakes;
  endtask

  task automatic wait_on_null();
    @(trio[nobody.idx]);
    ++null_wakes;
  endtask
`endif

  task automatic wait_on_string();
    @(trio[name.len()]);
    ++string_wakes;
  endtask

  task automatic wait_on_choice();
    @(choose ? pick_a : pick_b);
    ++choice_wakes;
  endtask

  task automatic wait_on_choice_element();
    @(choose_element ? trio[chosen_index] : span[other_index]);
    ++choice_element_wakes;
  endtask

  task automatic wait_on_modulo();
    @(evs[modulo%2]);
    ++modulo_wakes;
  endtask

  task automatic wait_on_span();
    @(span[span_index]);
    ++span_wakes;
  endtask

  // An index of an automatic variable of a process, waited on by a process it forks
  task automatic check_forked();
    int k = 0;
    fork
      begin
        @(trio[k]);
        ++forked_wakes;
      end
    join_none
    #1 k = 2;
    #1 ->trio[2];
    #1 `checkd(forked_wakes, 1);
  endtask

  task automatic wait_on_nested();
    @(grid[row][col]);
    ++nested_wakes;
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

  task automatic wait_on_far();
    @(choose_far ? trio[far_index] : trio[9]);
    ++far_wakes;
  endtask

  task automatic wait_on_null_flag();
    @(nobody_flag.flag ? trio[far_index] : trio[9]);
    ++null_flag_wakes;
  endtask
  /* verilator lint_on SELRANGE */

  task automatic wait_on_moved_out();
    @(evs[index] or fallback);
    ++moved_out_wakes;
  endtask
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
    // Assigning an element of an array likewise affects only waits started after, also at a
    // constant index or one computed from a variable or an argument
    evs[0] = f;
    evs[1] = f;
    fork
      wait_on_element();
      wait_on_computed();
      wait_on_constant();
      wait_on_argument(1);
      wait_on_argument_computed(0);
    join_none
    #1 evs[0] = g;
    evs[1] = g;
    #1 ->g;
    #1 `checkd(element_wakes, 0);
    `checkd(computed_wakes, 0);
    `checkd(constant_wakes, 0);
    `checkd(argument_wakes, 0);
    `checkd(argument_computed_wakes, 0);
    ->f;
    #1 `checkd(element_wakes, 1);
    `checkd(computed_wakes, 1);
    `checkd(constant_wakes, 1);
    `checkd(argument_wakes, 1);
    `checkd(argument_computed_wakes, 1);
    fork
      wait_on_element();
      wait_on_computed();
      wait_on_constant();
      wait_on_argument(1);
      wait_on_argument_computed(0);
    join_none
    #1 ->g;
    #1 `checkd(element_wakes, 2);
    `checkd(computed_wakes, 2);
    `checkd(constant_wakes, 2);
    `checkd(argument_wakes, 2);
    `checkd(argument_computed_wakes, 2);
    // Likewise for an array with descending bounds not starting at zero
    span[3] = f;
    fork
      wait_on_span();
    join_none
    #1 span[3] = g;
    #1 ->g;
    #1 `checkd(span_wakes, 0);
    ->f;
    #1 `checkd(span_wakes, 1);
    // A change of the variables an index reads that selects the same element is not a change of
    // the element waited on
    evs[1] = f;
    fork
      wait_on_modulo();
    join_none
    #1 evs[1] = g;
    #1 modulo = 5;
    #1 ->f;
    #1 `checkd(modulo_wakes, 1);
    // A wait on an element follows a change of the index, also of an index read from an array,
    // a class or structure member, a queue, a real or a string, or an automatic variable of the
    // process forking the wait
    lut[1] = 0;
    pick_s.idx = 0;
    queued_index.push_back(0);
    fork
      wait_on_lut();
      wait_on_member();
      wait_on_real();
      wait_on_struct();
      wait_on_queue_index();
      wait_on_string();
    join_none
    #1 lut[1] = 2;
    picker.idx = 2;
    real_index = 2.0;
    pick_s.idx = 2;
    queued_index[0] = 2;
    name = "ab";
    #1 ->trio[2];
    #1 `checkd(lut_wakes, 1);
    `checkd(member_wakes, 1);
    `checkd(real_wakes, 1);
    `checkd(struct_wakes, 1);
    `checkd(queue_index_wakes, 1);
    `checkd(string_wakes, 1);
    check_forked();
`ifdef VERILATOR
    // Likewise for an index read through a class handle null when the wait starts
    fork
      wait_on_null();
    join_none
    #1 nobody = new;
    nobody.idx = 2;
    #1 ->trio[2];
    #1 `checkd(null_wakes, 1);
    // Likewise for an index that cannot be out of range
    fork
      wait_on_null_two();
    join_none
    #1 nobody_two = new;
    nobody_two.two = 2'd3;
    #1 ->quad[3];
    #1 `checkd(null_two_wakes, 1);
`endif
    // Likewise for indices that cannot be out of range, and one of an odd width
    fork
      wait_on_duo();
      wait_on_seven();
    join_none
    #1 duo_index = 1'b1;
    seven_index = 3'd6;
    #1 ->duo[1];
    ->seven[6];
    #1 `checkd(duo_wakes, 1);
    `checkd(seven_wakes, 1);
    quad[1] = f;
    fork
      wait_on_quad();
    join_none
    #1 quad[1] = g;
    #1 ->g;
    #1 `checkd(quad_wakes, 0);
    ->f;
    #1 `checkd(quad_wakes, 1);
    // Likewise for an event selected by a condition
    fork
      wait_on_choice();
    join_none
    #1 choose = 1'b1;
    #1 ->pick_a;
    #1 `checkd(choice_wakes, 1);
    // Likewise for an element selected by a condition, which follows the index of the element
    // selected, not that of the other
    fork
      wait_on_choice_element();
    join_none
    #1 choose_element = 1'b1;
    #1 other_index = 3;
    #1 ->span[3];
    #1 `checkd(choice_element_wakes, 0);
    ->trio[1];
    #1 `checkd(choice_element_wakes, 1);
    // Likewise for an element selected by a condition from elements
    fork
      wait_on_pair();
    join_none
    #1 choose_pair = 1'b1;
    #1 ->duo[0];
    #1 `checkd(pair_wakes, 0);
    ->duo[1];
    #1 `checkd(pair_wakes, 1);
    // Likewise for an index of the other element
    fork
      wait_on_sel_index();
    join_none
    #1 sel_index = 1;
    #1 ->trio[0];
    #1 `checkd(sel_index_wakes, 0);
    ->trio[1];
    #1 `checkd(sel_index_wakes, 1);
    // Likewise for an element of a dynamic array
    dyn = new[3];
    fork
      wait_on_dyn();
    join_none
    #1 dyn_index = 2;
    #1 ->dyn[0];
    #1 `checkd(dyn_wakes, 0);
    ->dyn[2];
    #1 `checkd(dyn_wakes, 1);
    // Likewise for an element of an array of arrays
    grid[1][2] = f;
    fork
      wait_on_nested();
    join_none
    #1 grid[1][2] = g;
    #1 ->g;
    #1 `checkd(nested_wakes, 0);
    ->f;
    #1 `checkd(nested_wakes, 1);
    fork
      wait_on_nested();
    join_none
    #1 ->g;
    #1 `checkd(nested_wakes, 2);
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
`ifdef VERILATOR
    // An event reached through a class handle is read through it, even if null at first
    fork
      wait_on_holder();
    join_none
    #1 holder = new;
    ->holder.e;
    #1 `checkd(holder_wakes, 1);
    // An element at an index out of range is not one in range, so is not woken by an event an
    // element held when the wait started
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
    // Likewise for an element selected by a condition from one out of range
    trio[1] = f;
    fork
      wait_on_far();
    join_none
    #1 trio[1] = g;
    #1 ->g;
    #1 `checkd(far_wakes, 0);
    ->f;
    #1 `checkd(far_wakes, 1);
    // Likewise with a condition read through a null handle
    fork
      wait_on_null_flag();
    join_none
    #1 nobody_flag = new;
    nobody_flag.flag = 1'b1;
    #1 ->trio[far_index];
    #1 `checkd(null_flag_wakes, 1);
    // Likewise for an index changed to be out of range
    evs[1] = f;
    index = 1;
    fork
      wait_on_moved_out();
    join_none
    #1 index = 3;
    #1 ->f;
    #1 `checkd(moved_out_wakes, 0);
    ->fallback;
    #1 `checkd(moved_out_wakes, 1);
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
