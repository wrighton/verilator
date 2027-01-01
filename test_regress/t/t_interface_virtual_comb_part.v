// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface Iface (
    input clk
);
  logic [7:0] n = 0;
  always_ff @(posedge clk) n <= n + 2;
  function automatic logic [7:0] get();
    return n;
  endfunction
endinterface

module t;
  bit clk = 0;
  always #5 clk = !clk;
  Iface i (clk);
  virtual Iface vif = i;
  logic [7:0] plain = 0;
  always_ff @(posedge clk) plain <= plain + 1;

  function automatic logic [7:0] readN(virtual Iface v);
    // verilator no_inline_task
    return v.n;
  endfunction

  // Each writes a part of a variable, and reads another part, that nothing writes
  logic [15:0] vec = 0;
  logic [7:0] yVec;
  always_comb begin
    yVec = vif.n;
    vec[7:0] = yVec;
    if (vec[15:8] == 1) yVec = 0;
  end

  struct packed {
    logic [7:0] hi;
    logic [7:0] lo;
  } str = 0;
  logic [7:0] yStr;
  always_comb begin
    yStr = vif.n + plain;
    str.lo = yStr;
    yStr = yStr + str.hi;
  end

  // verilator lint_off MULTIDRIVEN
  logic [7:0] arr[3] = '{0, 0, 0};
  // verilator lint_on MULTIDRIVEN
  logic [7:0] yArr;
  always_comb begin
    yArr = vif.n;
    arr[0] = yArr;
    if (arr[2] == 1) yArr = 0;
  end

  // Reading the member in a method of the interface, and in a function
  logic [15:0] vecGet = 0;
  logic [7:0] yGet;
  always_comb begin
    yGet = vif.get();
    vecGet[7:0] = yGet;
    if (vecGet[15:8] == 1) yGet = 0;
  end

  logic [15:0] vecFunc = 0;
  logic [7:0] yFunc;
  always_comb begin
    yFunc = readN(vif);
    vecFunc[7:0] = yFunc;
    if (vecFunc[15:8] == 1) yFunc = 0;
  end

  initial begin
    for (int c = 1; c <= 4; ++c) begin
      @(posedge clk);
      #1;
      `checkd(yVec, 8'(2 * c));
      `checkd(vec, 16'(2 * c));
      `checkd(yStr, 8'(3 * c));
      `checkd(yArr, 8'(2 * c));
      `checkd(arr[0], 8'(2 * c));
      `checkd(yGet, 8'(2 * c));
      `checkd(yFunc, 8'(2 * c));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
