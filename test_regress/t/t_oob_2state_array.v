// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  logic clk = 1'b0;
  always #1 clk = ~clk;

  int idx = 0;
  bit a[0:2] = {1, 1, 1};

  always @(posedge clk) begin
    if (idx == 4) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
    else begin
      idx <= idx + 1;
      `checkh(a[idx], idx <= 2 ? 1 : 0);
    end
  end

  // An index with X or Z bits selects no element (IEEE 1800-2023 7.4.5): a read of a basic
  // element gives the default value and a write is ignored
  int arr8[8] = '{10, 11, 12, 13, 14, 15, 16, 17};
  int an[-2:5] = '{98, 99, 100, 101, 102, 103, 104, 105};
  int fx[8];
  int m2[4][4];
  int m2i[4][4];
  int calls = 0;
  bit [7:0] sa[8];
  bit [7:0] sb;
  bit [1:0] iq[$];
  event ev[8];
  localparam logic [1:0] QX = 2'bx1;
  localparam logic [2:0] PX = 3'bx01;
  localparam logic [2:0] PZ = 3'bz10;
  localparam logic [2:0] K1 = 3'd1;
  typedef bit [2:0] b3_t;
  class Arr;
    int arr[8];
  endclass
  function automatic int sideEffect();
    ++calls;
    return 3;
  endfunction
  always @(posedge clk) begin
    automatic int wx[8];
    automatic Arr c = new;
    `checkh(arr8[PX], 0);
    `checkh(arr8[PZ], 0);
    `checkh(arr8[PX^K1], 0);
    `checkh(an[PZ], 0);
    `checkh(arr8[K1], 11);
    // The X bits are masked out; the sum is three bits wide
    `checkh(arr8[(PX & 3'b000) | (1'b1 + 1'b1)], 12);
    wx[PX] = 6;
    wx[PZ] = 7;
    foreach (wx[k]) `checkh(wx[k], 0);
    m2[QX][1] = 8;
    foreach (m2[k, j]) `checkh(m2[k][j], 0);
    c.arr[PX] = 9;
    foreach (c.arr[k]) `checkh(c.arr[k], 0);
    // The right-hand side is still evaluated
    calls = 0;
    wx[PX] = sideEffect();
    `checkh(calls, 1);
    // The other indices of the target are still evaluated
    iq.push_back(0);
    m2i[QX][iq.pop_front()] = 10;
    `checkh(iq.size(), 0);
    // The other parts of a streaming target are still written
    {>>{sa[PX], sb}} = 16'h1234;
    `checkh(sb, 8'h34);
    // An event element read builds
    if (ev[PX].triggered) $display("triggered");
`ifdef TEST_X_ASSIGN_0
    // A two-state cast makes the X bits 0 (IEEE 1800-2023 6.24.1)
    `checkh(arr8[b3_t'(PX)], 11);
`endif
  end
  // verilator lint_off SELRANGE
  always @(posedge clk) begin
    automatic int wx[8];
    `checkh(arr8[3'bx01], 0);
    `checkh(arr8[3'bz01], 0);
    `checkh(an[3'b1z1], 0);
    wx[3'bx01] = 4;
    wx[3'bz01] = 5;
    foreach (wx[k]) `checkh(wx[k], 0);
  end
  // A force or release through such an index still builds
  initial begin
    force fx[3'bx01] = 1;
    release fx[3'bx01];
  end
  // verilator lint_on SELRANGE
endmodule
