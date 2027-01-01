// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An element of a queue or dynamic array at an index over 32 bits, in the index of the target of a
// nonblocking assignment. Reading it writes a temporary, which is not the target.

module t;
  logic clk = 0;
  logic [63:0] idx = 4;
  logic [63:0] beyond = 64'h1_0000_0004;
  logic [39:0] queue[$] = '{0, 0, 0, 0, 8};
  logic [39:0] dyn[] = '{0, 0, 0, 0, 16};
  logic value = 1;

  // Written by nonblocking assignments only
  logic [31:0] part = 0;
  logic [31:0] one = 0;
  logic [95:0] wide = 0;
  struct packed {
    logic [15:0] hi;
    logic [15:0] lo;
  } fields = 0;
  logic [31:0] outside = 0;
  always @(posedge clk) begin
    part[5'(queue[idx&7])+:2] <= {1'b0, value};
    part[5'(dyn[idx&7])+:2] <= 2'd3;
    value = 0;
  end
  always @(posedge clk) begin
    one[5'(queue[idx&7])] <= 1;
    one[5'(dyn[idx&7])] <= 1;
    wide[7'(dyn[queue[idx&7]>>1])+:40] <= 40'h12345;
    fields.lo[4'(queue[idx&7])] <= 1;
    outside[5'(queue[beyond])+:4] <= 4'hf;
  end

  // Other bits also written by a blocking assignment
  logic [31:0] mixed = 0;
  logic [31:0] mixed_two = 0;
  always @(posedge clk) begin
    mixed[31] = 1;
    mixed[5'(queue[idx&7])+:2] <= 2'd3;
  end
  always @(negedge clk) mixed_two[31] = 1;
  always @(posedge clk) begin
    mixed_two[5'(dyn[idx&7])] <= 1;
    mixed_two[5'(queue[idx&7])+:3] <= 3'd5;
  end

  // Likewise, with a side effect in the index, evaluated once
  logic [63:0] pop64[$] = '{4, 1, 2};
  logic [31:0] pop32[$] = '{4, 1, 2};
  logic [31:0] pop_direct[$] = '{8, 1, 2};
  logic [31:0] pop_value[$] = '{4, 1, 3, 2};
  logic [4:0] places[$] = '{0, 3, 0, 5, 8};
  logic [31:0] once64 = 0;
  logic [31:0] once32 = 0;
  logic [31:0] once_direct = 0;
  logic [31:0] once_only = 0;
  logic [31:0] once_value = 0;
  logic [31:0] once_values = 0;
  always @(posedge clk) begin
    once64[31] = 1;
    once64[places[pop64.pop_front()]] <= 1;
    once64[places[pop64.pop_back()]+:2] <= 2'd3;
    once32[31] = 1;
    once32[places[pop32.pop_front()]] <= 1;
    once_direct[31] = 1;
    once_direct[pop_direct.pop_front()+:2] <= 2'd3;
    once_only[places[pop_direct.pop_front()]] <= 1;
    // A value reading what the index changes, and one with a side effect
    once_value[31] = 1;
    once_value[places[pop_value.pop_front()]+:4] <= 4'(pop_value[0]);
    once_values[31] = 1;
    once_values[places[pop_value.pop_back()+1]+:4] <= 4'(pop_value.pop_front() + 8);
  end

  // Likewise, with a delay
  logic [31:0] pop_late[$] = '{4, 1, 3, 2};
  logic [31:0] late = 0;
  logic [31:0] late_mixed = 0;
  logic [7:0] late_elems[9];
  always @(posedge clk) begin
    late[places[pop_late.pop_front()]+:2] <= #1 2'd3;
    late_elems[4'(places[pop_late.pop_front()])] <= #1 8'h9a;
    late_mixed[31] = 1;
    late_mixed[places[pop_late.pop_front()]+:2] <= #1 2'd3;
  end

  // After a task with side effects in the targets of its nonblocking assignments
  int calls = 0;
  logic [31:0] after = 0;
  logic [7:0] whole = 0;
  logic [7:0] elems[4];
  logic [7:0] others[4];
  function automatic logic [1:0] count();
    calls = calls + 1;
    return 2'(calls);
  endfunction
  task automatic assign_delayed();
    {whole, elems[2'(calls++)]} <= #1 16'h1234;
    others[count()] <= #1 8'h56;
  endtask
  always @(posedge clk) begin
    assign_delayed();
    after[5'(queue[idx&7])+:2] <= 2'd1;
  end

  initial begin
    #5 clk = 1;
    #2;
    `checkh(part, 32'h0003_0100);
    `checkh(one, 32'h0001_0100);
    `checkh(wide, 96'h12345 << 16);
    `checkh(fields, 32'h0000_0100);
    `checkh(outside, 32'h0000_000f);
    `checkh(mixed, 32'h8000_0300);
    `checkh(mixed_two, 32'h0001_0500);
    `checkh(once64, 32'h8000_0103);
    `checkh(pop64.size(), 1);
    `checkh(once32, 32'h8000_0100);
    `checkh(pop32.size(), 2);
    `checkh(once_direct, 32'h8000_0300);
    `checkh(once_only, 32'h0000_0008);
    `checkh(pop_direct.size(), 1);
    `checkh(once_value, 32'h8000_0100);
    `checkh(once_values, 32'h8000_0120);
    `checkh(pop_value.size(), 1);
    `checkh(after, 32'h0000_0100);
    `checkh(calls, 2);
    `checkh(pop_late.size(), 1);
    `checkh(late, 32'h0000_0300);
    `checkh(late_elems[3], 8'h9a);
    `checkh(late_mixed, 32'h8000_0060);
    `checkh(whole, 8'h12);
    `checkh(elems[0], 8'h34);
    `checkh(others[2], 8'h56);
    #3 clk = 0;
    #1;
    `checkh(mixed_two, 32'h8001_0500);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
