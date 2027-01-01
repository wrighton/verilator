// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Functions that call others with their own variables as output, inout or ref arguments. Those
// with no other side effect are pure, so are supported where a call might be made any number of
// times. The side effects of the others are kept, also where the result of the call does not
// matter.

class Item;
  int value;
  static int created;
  function new();
    created = created + 1;
  endfunction
  virtual function void touch();
    int own;
    own = 1;
  endfunction
  function void get_one(output int out);
    out = 1;
  endfunction
  function bit write_own_member();
    int out;
    get_one(out);
    return add_to_member(out);
  endfunction
  function bit add_to_member(input int addend);
    value = value + addend;
    return 1'b1;
  endfunction
endclass

class CountingItem extends Item;
  virtual function void touch();
    value = value + 1;
  endfunction
endclass

class PlainItem;
  function new();
    int own;
    own = 1;
  endfunction
endclass

class RandomItem;
  int randomized;
  function void post_randomize();
    randomized = randomized + 1;
  endfunction
endclass

interface Bus;
  int value;
endinterface

module t (
    input clk
);

  int one = 1;
  PlainItem plain_item = new;

  function automatic bit get_next(input int in, output int out);
    out = in + 1;
    return in[0];
  endfunction

  function automatic void do_nothing();
  endfunction
  function automatic void increment(inout int value);
    value = value + 1;
  endfunction
  function automatic void increment_ref(ref int value);
    value = value + 1;
  endfunction

  // No side effects
  function automatic int next(input int in);
    int out;
    void'(get_next(in, out));
    return out;
  endfunction
  function automatic int next_by_operators(input int in);
    int out;
    do_nothing();
    if (get_next(in, out) && !get_next(in + 1, out)) return out - 1;
    return out + (get_next(in, out) ? 1 : 0);
  endfunction
  function automatic int next_by_elements(input int in);
    struct {
      int unused;
      int member;
    } outs[2];
    for (int i = 0; i < 2; ++i) void'(get_next(in + i, outs[i].member));
    case (outs[1].member - outs[0].member)
      1: return outs[0].member;
      default: return 0;
    endcase
  endfunction
  // verilator lint_off REALCVT
  // verilator lint_off WIDTHEXPAND
  // verilator lint_off WIDTHTRUNC
  function automatic int next_by_other_types(input int in);
    bit [6:0] narrower;
    longint wider;
    real number;
    void'(get_next(in, narrower));
    void'(get_next(in, wider));
    void'(get_next(in, number));
    return int'(narrower) + int'(wider) - int'(number);
  endfunction
  // verilator lint_on REALCVT
  // verilator lint_on WIDTHEXPAND
  // verilator lint_on WIDTHTRUNC
  function automatic int next_by_queues(input int in);
    int outs[$];
    int counts[int];
    outs[0] = 0;
    void'(get_next(in, outs[1]));
    counts[in] = 1;
    return outs[1] + counts[in] - 1;
  endfunction
  function automatic int next_by_updates(input int in);
    increment(in);
    increment_ref(in);
    return in - 1;
  endfunction
  function automatic int next_by_recursion(input int in);
    int out;
    if (in == 0) return 1;
    void'(get_next(next_by_recursion(in - 1), out));
    return out;
  endfunction
  function automatic int next_by_levels(input int in);
    return next(next(in)) - one;
  endfunction
  // Copies an object, but does not return the copy
  function automatic int next_by_copy(input int in);
    int out;
    PlainItem copied;
    void'(get_next(in, out));
    copied = copy_item(plain_item);
    return copied == plain_item ? 0 : out;
  endfunction

  int cyc = 0;
  int count = 0;
  int count_by_operators = 0;
  int count_by_elements = 0;
  int count_by_other_types = 0;
  int count_by_queues = 0;
  int count_by_updates = 0;
  int count_by_recursion = 0;
  int count_by_levels = 0;
  int forced;
  bit called_before;

  initial called_before = cyc == 0 && next(cyc) == 1;
  always @(next(cyc)) count = count + 1;
  always @(next_by_operators(cyc)) count_by_operators = count_by_operators + 1;
  always @(next_by_elements(cyc)) count_by_elements = count_by_elements + 1;
  always @(next_by_other_types(cyc)) count_by_other_types = count_by_other_types + 1;
  always @(next_by_queues(cyc)) count_by_queues = count_by_queues + 1;
  always @(next_by_updates(cyc)) count_by_updates = count_by_updates + 1;
  always @(next_by_recursion(cyc)) count_by_recursion = count_by_recursion + 1;
  always @(next_by_levels(cyc)) count_by_levels = count_by_levels + 1;
  initial force forced = next(cyc);
  assert property (@(posedge clk) cyc == 0 || $past(next(cyc)) == cyc);
  assert property (@(posedge clk) cyc == 0 || $past(next_by_copy(cyc)) == cyc);

  // Side effects
  Item item = new;
  Bus bus ();
  Bus other_bus ();
  virtual Bus bus_handle = other_bus;
  int variable = 0;

  function automatic bit write_variable();
    int out;
    void'(get_next(0, out));
    variable = variable + out;
    return 1'b1;
  endfunction
  function automatic bit update_variable();
    int out;
    void'(get_next(0, out));
    increment(variable);
    increment_ref(variable);
    return 1'b1;
  endfunction
  function static bit write_static();
    int calls;
    calls = calls + 1;
    return calls == 3;
  endfunction
  function automatic bit write_static_deeper();
    int out;
    void'(get_next(0, out));
    return write_static();
  endfunction
  function automatic bit write_member(input Item handle);
    int out;
    void'(get_next(handle.value, out));
    handle.value = out;
    return 1'b1;
  endfunction
  function automatic bit write_member_deeper(input Item handle);
    int out;
    void'(get_next(0, out));
    return write_member(handle) && out == 1;
  endfunction
  function automatic bit add_to_member(input Item handle);
    handle.value = handle.value + 1;
    return 1'b1;
  endfunction
  function automatic bit call_add_to_member(input Item handle);
    return add_to_member(handle);
  endfunction
  function automatic bit write_member_deepest(input Item handle);
    int out;
    void'(get_next(0, out));
    return call_add_to_member(handle) && out == 1;
  endfunction
  function automatic bit call_virtual_by_recursion(input Item handle, input int levels);
    bit result;
    if (levels == 0) return 1'b1;
    result = call_virtual_by_recursion(handle, levels - 1);
    handle.touch();
    return result;
  endfunction
  function automatic bit write_member_by_next(input Item handle);
    handle.value = next(handle.value);
    return 1'b1;
  endfunction
  function automatic bit write_interface();
    int out;
    void'(get_next(0, out));
    bus.value = out;
    return 1'b1;
  endfunction
  function automatic bit write_interface_handle();
    int out;
    void'(get_next(1, out));
    bus_handle.value = out;
    return 1'b1;
  endfunction
  function automatic bit call_virtual(input Item handle);
    int out;
    void'(get_next(0, out));
    handle.touch();
    return 1'b1;
  endfunction
  function automatic bit create_item();
    int out;
    Item created;
    void'(get_next(0, out));
    created = new;
    return 1'b1;
  endfunction
  function automatic PlainItem get_new_item();
    PlainItem created;
    created = new;
    return created;
  endfunction
  function automatic PlainItem get_new_item_deeper();
    int out;
    void'(get_next(0, out));
    return get_new_item();
  endfunction
  function automatic PlainItem copy_item(input PlainItem source);
    PlainItem copied;
    copied = new source;
    return copied;
  endfunction
  function automatic PlainItem copy_item_deeper(input PlainItem source);
    int out;
    PlainItem copied;
    void'(get_next(0, out));
    copied = new source;
    return copied;
  endfunction
  function automatic bit randomize_item(input RandomItem handle);
    int out;
    void'(get_next(0, out));
    void'(handle.randomize());
    return 1'b1;
  endfunction
  function automatic int draw_random();
    int out;
    void'(get_next(0, out));
    return out + $urandom;
  endfunction
  function automatic bit stop_processes();
    int out;
    void'(get_next(0, out));
    disable fork;
    return 1'b1;
  endfunction

  bit always_true;
  CountingItem counting_item = new;
  RandomItem random_item = new;

  initial begin
    always_true = write_variable() || 1'b1;
    `checkd(variable, 1);
    always_true = update_variable() || 1'b1;
    `checkd(variable, 3);
    always_true = write_static() || 1'b1;
    always_true = write_static_deeper() || 1'b1;
    `checkd(write_static(), 1'b1);  // The third call
    always_true = write_member(item) || 1'b1;
    `checkd(item.value, 1);
    always_true = write_member_deeper(item) || 1'b1;
    `checkd(item.value, 2);
    always_true = write_member_deepest(item) || 1'b1;
    `checkd(item.value, 3);
    always_true = item.write_own_member() || 1'b1;
    `checkd(item.value, 4);
    always_true = write_member_by_next(item) || 1'b1;
    `checkd(item.value, 5);
    always_true = write_interface() || 1'b1;
    `checkd(bus.value, 1);
    always_true = write_interface_handle() || 1'b1;
    `checkd(other_bus.value, 2);
    always_true = call_virtual(counting_item) || 1'b1;
    `checkd(counting_item.value, 1);
    always_true = call_virtual_by_recursion(counting_item, 3) || 1'b1;
    `checkd(counting_item.value, 4);
    Item::created = 0;
    always_true = create_item() || 1'b1;
    `checkd(Item::created, 1);
    always_true = randomize_item(random_item) || 1'b1;
    `checkd(random_item.randomized, 1);
    always_true = randomize_item(random_item) inside {1'b0, 1'b1};
    `checkd(random_item.randomized, 2);
    `checkd(get_new_item() == get_new_item(), 1'b0);
    `checkd(get_new_item_deeper() == get_new_item_deeper(), 1'b0);
    `checkd(copy_item(plain_item) == copy_item(plain_item), 1'b0);
    `checkd(copy_item_deeper(plain_item) == copy_item_deeper(plain_item), 1'b0);
    `checkd(draw_random() == draw_random(), 1'b0);
    fork
      begin
        @(posedge clk);
        variable = 0;
      end
    join_none
    always_true = stop_processes() || 1'b1;
    repeat (2) @(posedge clk);
    `checkd(variable, 3);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    `checkd(forced, cyc + 1);
    if (cyc == 5) begin
      `checkd(called_before, 1'b1);
      `checkd(count, 5);
      `checkd(count_by_operators, 5);
      `checkd(count_by_elements, 5);
      `checkd(count_by_other_types, 5);
      `checkd(count_by_queues, 5);
      `checkd(count_by_updates, 5);
      `checkd(count_by_recursion, 5);
      `checkd(count_by_levels, 5);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
