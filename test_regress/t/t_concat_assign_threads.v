// DESCRIPTION: Verilator: Concatenation assignments with temporaries, run by several threads
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

package pkg;
  // The target of the assignment is local to the function
  function automatic logic [383:0] rotate(input logic [383:0] value, input int count);
    logic [255:0] hi;
    logic [127:0] lo;
    {hi, lo} = value;
    for (int i = 0; i < count; ++i) {hi, lo} = {hi[127:0] ^ 128'(i), lo, hi[255:128]};
    return {hi, lo};
  endfunction
endpackage

typedef struct {
  logic [255:0] hi;
  logic [127:0] lo;
} pair_t;

class Cls;
  logic [255:0] a;
  logic [127:0] b;
  logic [383:0] rotated;
  pair_t pair;
  int calls = 0;

  function new(int seed);
    rotated = {12{32'(seed) * 32'h9e37_79b9}};
    {a, b} = rotated;
    {pair.hi, pair.lo} = rotated;
  endfunction
  function logic [383:0] next();
    ++calls;
    return {a[127:0] ^ 128'(calls), b, a[255:128]};
  endfunction

  // In a function outside of the class
  function void rotate(int count);
    rotated = pkg::rotate(rotated, count);
  endfunction
  // The value reads the unpacked structure assigned, which a stream splits as well
  function void rotate_pair(int count);
    for (int i = 0; i < count; ++i) begin
      {>>{pair}} = {pair.hi[127:0] ^ 128'(i), pair.lo, pair.hi[255:128]};
    end
  endfunction
  // The value reads the variables assigned
  function void swap(int count);
    for (int i = 0; i < count; ++i) {a, b} = {a[127:0] ^ 128'(i), b, a[255:128]};
  endfunction
  // The value has a side effect
  function void swap_impure(int count);
    for (int i = 0; i < count; ++i) {a, b} = next();
  endfunction
  // The value is large
  function void swap_large(int count);
    for (int i = 0; i < count; ++i) begin
      {a, b} = {a[127:0] ^ (b >> 1) ^ (b >> 2) ^ (b >> 3) ^ (b >> 4), b, a[255:128]};
    end
  endfunction
endclass

module t (
    input logic clk
);
  localparam int N = 8;
  localparam int COUNT = 2000;
  Cls objs[N];
  int cyc = 0;

  initial for (int i = 0; i < N; ++i) objs[i] = new(i + 1);

  // Each on its own object, so several threads might run these at once. Without side effects like
  // $stop, as these would order the processes
  for (genvar g = 0; g < N; ++g) begin : gen_proc
    logic [383:0] got;
    logic [383:0] got_rotated;
    logic [383:0] got_pair;
    logic [383:0] exp = {12{32'(g + 1) * 32'h9e37_79b9}};
    logic [383:0] exp_rotated = {12{32'(g + 1) * 32'h9e37_79b9}};
    logic [127:0] low;
    int calls = 0;
    always @(posedge clk) begin
      objs[g].swap(COUNT);
      objs[g].swap_impure(COUNT);
      objs[g].swap_large(COUNT);
      got <= {objs[g].a, objs[g].b};
      objs[g].rotate(COUNT);
      got_rotated <= objs[g].rotated;
      objs[g].rotate_pair(COUNT);
      got_pair <= {objs[g].pair.hi, objs[g].pair.lo};
      // The same without concatenations as targets
      for (int i = 0; i < COUNT; ++i) begin
        exp = {exp[255:128] ^ 128'(i), exp[127:0], exp[383:256]};
        exp_rotated = {exp_rotated[255:128] ^ 128'(i), exp_rotated[127:0], exp_rotated[383:256]};
      end
      for (int i = 0; i < COUNT; ++i) begin
        calls = calls + 1;
        exp = {exp[255:128] ^ 128'(calls), exp[127:0], exp[383:256]};
      end
      for (int i = 0; i < COUNT; ++i) begin
        low = exp[127:0];
        exp = {exp[255:128] ^ (low >> 1) ^ (low >> 2) ^ (low >> 3) ^ (low >> 4), low, exp[383:256]};
      end
    end
    always @(negedge clk) begin
      if (cyc > 0) begin
        `checkh(got, exp);
        `checkh(got_rotated, exp_rotated);
        `checkh(got_pair, exp_rotated);
      end
    end
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
