// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The index of a compound assignment or an increment calls a function that calls the function with
// that, which is declared first

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  int array[4];
  int calls;
  function int add(int n);
    array[index(n)] += 2;
    return array[1];
  endfunction
  function int index(int n);
    calls = calls + 1;
    if (n > 0) void'(add(n - 1));
    return 1;
  endfunction
endclass

module t;
  int array[4];
  int matrix[2][4];
  bit [3:0][7:0] bytes;
  int calls = 0;

  // Of an element of an unpacked array
  function automatic int add(int n);
    array[index(n)] += 2;
    return array[1];
  endfunction
  function automatic int index(int n);
    calls = calls + 1;
    if (n > 0) void'(add(n - 1));
    return 1;
  endfunction

  // Of an element of a packed array, as a value
  function automatic int post(int n);
    int value;
    value = 32'(bytes[post_index(n)]++);
    return value;
  endfunction
  function automatic int post_index(int n);
    return n > 0 ? post(n - 1) * 0 + 2 : 2;
  endfunction

  // With two such indexes
  function automatic void both(int n);
    ++matrix[row(n)][row(n)];
  endfunction
  function automatic int row(int n);
    calls = calls + 1;
    if (n > 0) both(n - 1);
    return 1;
  endfunction

  initial begin
    Cls c;
    `checkd(add(0), 2);
    `checkd(add(2), 8);
    `checkd(calls, 4);
    `checkd(post(0), 0);
    `checkd(post(2), 3);
    `checkd(bytes[2], 8'd4);
    calls = 0;
    both(1);
    `checkd(matrix[1][1], 3);
    `checkd(calls, 6);
    c = new;
    `checkd(c.add(2), 6);
    `checkd(c.calls, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
