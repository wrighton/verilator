// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Equal calls of a function that makes the object it returns return different objects
// (IEEE 1800-2023 8.4, 8.12)

module t;
  class Item;
    int value = 5;
    function Item get_copy();
      get_copy = new this;
    endfunction
  endclass
  typedef struct {
    int number;
    Item item;
  } struct_t;
  typedef struct {
    int number;
    int one;
  } plain_t;

  function automatic Item get_same(input Item item);
    return item;
  endfunction
  function automatic Item get_copy(input Item item);
    Item copied;
    copied = new item;
    return copied;
  endfunction
  function automatic Item get_copy_deeper(input Item item);
    return get_copy(item);
  endfunction
  function automatic struct_t get_copy_in_struct(input Item item);
    struct_t copied;
    copied.number = 1;
    copied.item = get_copy(item);
    return copied;
  endfunction
  function automatic plain_t get_plain(input Item item);
    plain_t plain;
    plain.number = item.value;
    plain.one = 1;
    return plain;
  endfunction
  function automatic int get_value_of_copy(input Item item);
    Item copied;
    copied = get_copy(item);
    return copied.value;
  endfunction

  Item item = new;
  bit one = 1;

  initial begin
    `checkd(get_copy(item) == get_copy(item), 1'b0);
    `checkd(get_copy(item) != get_copy(item), 1'b1);
    `checkd(get_copy(item) === get_copy(item), 1'b0);
    `checkd(get_copy(item) !== get_copy(item), 1'b1);
    if (get_copy(item) inside {get_copy(item)}) $stop;
    `checkd(get_copy_deeper(item) == get_copy_deeper(item), 1'b0);
    `checkd(get_copy_in_struct(item) == get_copy_in_struct(item), 1'b0);
    `checkd(item.get_copy() == item.get_copy(), 1'b0);
    `checkd((one ? get_copy(item) : item) == (one ? get_copy(item) : item), 1'b0);
    `checkd(get_same(item) == get_same(item), 1'b1);
    `checkd(get_value_of_copy(item) == get_value_of_copy(item), 1'b1);
    `checkd(get_plain(item) == get_plain(item), 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
