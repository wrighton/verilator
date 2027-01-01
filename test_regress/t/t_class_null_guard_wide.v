// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Wide members read through a handle only after a test that it is not null

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  class Item;
    bit [99:0] w;
    bit [69:0] a;
    bit [99:0] arr[3];
    int n;
  endclass

  function automatic int pick(Item h, bit [99:0] v);
    return (h != null ? (h.w ^ v) : 100'd7) == 7 ? 1 : 0;
  endfunction

  bit clk = 0;
  Item clocked;
  bit [99:0] mask;
  int hits = 0;
  Item items[3];
  bit [99:0] lists[3][$];
  int idx;
  int sum;
  always @(posedge clk) if (clocked != null && (clocked.w & mask) != 0) hits <= hits + 1;

  initial begin
    automatic Item nul;
    automatic Item h = new;
    automatic bit [99:0] v = 100'h8_0000_0000_0000_0000_0000_0005;
    automatic int pos = $c("1");
    automatic int count = 0;
    h.w = 100'h8_0000_0000_0000_0000_0000_0000;
    h.a = 70'h3;
    h.arr[1] = 100'h9;
    h.n = 1;

    // The left operand of '&&' and '||' decides
    if (nul != null && (nul.w & v) != 0) count++;
    if (nul != null && nul.n > 0 && (nul.w ^ v) != 0) count++;
    if (nul != null && |(nul.w | v)) count++;
    if (nul != null && nul.w + 1 > v) count++;
    if (nul != null && (nul.w >> pos) != 0) count++;
    if (nul != null && {nul.a, nul.a} != 0) count++;
    if (nul != null && nul.w[pos+:70] == 3) count++;
    if (nul != null && nul.arr[pos] == v) count++;
    if (!(nul == null || (nul.w & v) == 0)) count++;
    while (nul != null && (nul.w - 1) != 0) count++;
    `checkd(count, 0);

    // It does not
    if (h != null && (h.w & v) != 0) count++;
    if (h != null && h.n > 0 && (h.w ^ v) == 5) count++;
    if (h != null && h.w + 1 > h.w) count++;
    if (h != null && (h.w >> pos) != 0) count++;
    if (h != null && {h.a, h.a} != 0) count++;
    if (h != null && h.arr[pos] + 1 == 10) count++;
    if (h == null || (h.w & ~v) == 0) count++;
    `checkd(count, 7);

    // Nested
    if ((nul != null && (nul.w & v) != 0) || (h != null && (h.w & v) != 0)) count++;
    if (h != null && ((h.w & v) != 0) && !(nul != null && (nul.w + 1) != 0)) count++;
    `checkd(count, 9);

    // In an arm of '?:', which may be narrow
    `checkd(nul != null ? (nul.w + 1) == 0 : 1'b1, 1'b1);
    `checkd(h == null ? 1'b0 : (h.w + 1) == 100'h8_0000_0000_0000_0000_0000_0001, 1'b1);
    `checkd(pick(null, v), 1);
    `checkd(pick(h, v), 0);

    // The handle is an element of an array, at an index that may be out of range
    foreach (items[i]) begin
      items[i] = new;
      items[i].w = 100'(i) + 100'h8_0000_0000_0000_0000_0000_0000;
    end
    for (int i = -1; i < 4; ++i) begin
      idx = i;
      #1;
      sum = 9;
      if (idx >= 0 && idx < 3) sum = 32'((items[idx].w + 1) >> 1);
      else sum = 7;
      `checkd(sum, i >= 0 && i < 3 ? 32'((100'(i) + 1) >> 1) : 7);
      `checkd(idx inside {[0 : 2]} ? 32'((items[idx].w ^ v) & 7) : 8,
              i >= 0 && i < 3 ? 32'(i ^ 5) : 8);
      if (idx < 0 || idx >= 3 || (items[idx].w & 3) == 100'(idx)) count++;
    end
    `checkd(count, 14);

    // One expression reads through a handle and an element of a queue in an array
    foreach (lists[i]) lists[i].push_back(100'(i) + 100'h8_0000_0000_0000_0000_0000_0008);
    for (int i = -1; i < 4; ++i) begin
      idx = i;
      #1;
      `checkd(idx inside {[0 : 2]} && h != null ? 32'((h.w ^ lists[idx][0]) & 15) : 3,
              i >= 0 && i < 3 ? 32'(8 + i) : 3);
      `checkd(idx inside {[0 : 2]} && nul != null ? 32'((nul.w ^ lists[idx][0]) & 15) : 3, 3);
      `checkd(nul != null ? 32'(nul.w >> 1) : idx inside {[0 : 2]} ? 32'(lists[idx][0][0+:4]) : 4,
              i >= 0 && i < 3 ? 32'(8 + i) : 4);
      if (nul == null || (nul.w & lists[idx][0]) == 0) count++;
    end
    `checkd(count, 19);

    // In clocked logic
    mask = v;
    #1 clk = 1;
    #1 clk = 0;
    `checkd(hits, 0);
    clocked = h;
    #1 clk = 1;
    #1 clk = 0;
    `checkd(hits, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
