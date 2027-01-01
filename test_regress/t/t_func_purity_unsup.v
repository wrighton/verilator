// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int x;

  // Functions writing their own variables by output arguments, but also with a side effect
  function automatic int get_next(input int in, output int out);
    out = in + 1;
    return in;
  endfunction
  function automatic int draw_random(input int in);
    int out;
    void'(get_next(in, out));
    return out + $urandom;
  endfunction
  function automatic int check_input(input int in);
    int out;
    void'(get_next(in, out));
    assert (in > 0);
    return out;
  endfunction
  function automatic int write_variable(input int in);
    void'(get_next(in, x));
    return in;
  endfunction

  function automatic int read_file(input int in, output int out);
    out = $fgetc(in);
    return in;
  endfunction
  function automatic int read_file_deeper(input int in);
    int out;
    void'(read_file(in, out));
    return out;
  endfunction
  import "DPI-C" function int import_next(input int in);
  function automatic int call_import(input int in);
    int out;
    void'(get_next(in, out));
    return import_next(out);
  endfunction
  class Item;
    int value = 1;
  endclass
  function automatic int create_item(input int in);
    int out;
    Item item;
    void'(get_next(in, out));
    item = new;
    return out + item.value;
  endfunction

  always @(draw_random(x));
  always @(read_file_deeper(x));
  always @(call_import(x));
  always @(create_item(x));
  always @(check_input(x));
  always @(write_variable(x));

endmodule
