// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// What a method writes in an argument of a call, as its key, is written, also if the function does
// not read the argument
module t (
    input clk
);

  int cyc = 0;
  int as[int];
  int as_str[string];
  int arr[4] = '{3, 2, 1, 0};
  int key;
  string key_str;
  int key_read;
  int key_unread;
  int x;
  int x_unread;

  function automatic int unread(input int unused);
    return 5;
  endfunction
  function automatic int same(input int value);
    return value;
  endfunction
  task automatic bump(inout int value);
    value += 10;
  endtask
  function automatic int unsigned zero(input bit signed [7:0] unused);
  endfunction
  function automatic logic [7:0] read_and_set(inout logic [7:0] value);
    read_and_set = value;
    value = 1;
  endfunction
  // An index with a call in it, known to be constant
  task automatic constant_index();
    bit [1:0][2:0] sel[2];
    longint low;
    shortint data[4];
    logic [7:0] got;
    data[0] = 3;
    // verilator lint_off WIDTH
    // verilator lint_off SIDEEFFECT
    got = read_and_set(data[sel[zero(1)][sel[1][1][cyc+:2]][low[1+:5]]]);
    // verilator lint_on SIDEEFFECT
    // verilator lint_on WIDTH
    `checkd(got, 3);
    `checkd(data[0], 1);
  endtask

  initial begin
    as[3] = 1;
    as[7] = 2;
    as_str["a"] = 1;
    as_str["b"] = 2;
    // The key is a known constant before each call
    key = -1;
    x = unread(as.first(key));
    `checkd(key, 3);
    `checkd(x, 5);
    x = same(as.next(key));
    `checkd(key, 7);
    `checkd(x, 1);
    key = 7;
    x = unread(as.prev(key));
    `checkd(key, 3);
    key = -1;
    x = same(as.last(key));
    `checkd(key, 7);
    key_str = "z";
    x = same(as_str.first(key_str));
    `checkd(key_str == "a", 1);
    // In the index of an argument that is also written
    key = -1;
    bump(arr[as.first(key)]);
    `checkd(key, 3);
    `checkd(arr[1], 12);
    // Not written, and not inserted, by the copy to the argument
    `checkd(as.num(), 2);
    x = same(as[9]);
    `checkd(as.num(), 2);
    constant_index();
    constant_index();
  end

  always @(posedge clk) if (cyc == 1 || cyc == 2) x = same(as.next(key_read));
  always @(posedge clk) if (cyc == 1 || cyc == 2) x_unread = unread(as.next(key_unread));

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 5) begin
      `checkd(key_read, 7);
      `checkd(key_unread, 7);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
