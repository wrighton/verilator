// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An always_comb is not sensitive to what it writes (IEEE 1800-2023 9.2.2.2.1), but it
// re-runs when a variable it reads changes, including one computed from what it wrote

module t;

  // Test: the process reads nets computed from a variable it writes later
  function automatic logic [14:0] twice(input logic [14:0] v);
    // verilator no_inline_task
    return v * 15'd2;
  endfunction

  logic [14:0] a;
  // verilator lint_off UNOPTFLAT
  logic [14:0] y;
  logic [14:0] z;
  logic [14:0] q;
  wire [14:0] w = y + 15'd1;
  wire [7:0] v = y[10:3];
  // verilator lint_on UNOPTFLAT
  always_comb begin
    z = w ^ {7'd0, v};
    y = a;
    q = twice(z) ^ {v, 7'd0};
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      a = 15'(m * 4597 + 11);
      #1;
      `checkh(y, a);
      `checkh(z, 15'(a + 15'd1) ^ {7'd0, a[10:3]});
      `checkh(q, 15'(2 * (15'(a + 15'd1) ^ {7'd0, a[10:3]})) ^ {a[10:3], 7'd0});
    end
  end

  // Test: the process reads nets computed from a variable it wrote before, but its result
  // depends on how many times it runs, as it calls a method that keeps state
  class Counter;
    logic [7:0] s;
    function logic [7:0] step(input logic reset, input logic [1:0] hint);
      if (reset) s = 0;
      else if (s < 8'd8 && (hint != 2'd3 || s >= 8'd3)) s = s + 8'd1;
      return s;
    endfunction
  endclass

  Counter counter = new;
  logic en4;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y4;
  logic [7:0] b4;
  wire [1:0] early4 = (y4 < 8'd3) ? y4[1:0] : 2'd3;
  wire [7:0] late4 = (y4 * 8'd3) ^ 8'h59;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    y4 = counter.step(!en4, early4);
    b4 = 8'(twice(15'(late4)));
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      en4 = 0;
      #1;
      `checkh(y4, 8'd0);
      en4 = 1;
      #1;
      `checkh(y4, 8'd8);
      `checkh(b4, 8'(2 * ((8'd8 * 8'd3) ^ 8'h59)));
    end
  end

  // Test: the process reads a net computed from a variable it wrote before, but its result
  // depends on how many times it runs, as it reads that variable before writing it
  logic en;
  logic [7:0] limit;
  // verilator lint_off UNOPTFLAT
  logic [7:0] y3;
  logic [7:0] z3;
  logic [7:0] q3;
  wire [7:0] w3 = (y3 * 8'd3) ^ 8'h59;
  // verilator lint_on UNOPTFLAT
  always_comb begin
    if (!en) y3 = 0;
    else if (y3 < limit) y3 = y3 + 8'd1;
    else y3 = y3;
    z3 = w3;
    q3 = 8'(twice(15'(z3)));
  end

  initial begin
    for (int m = 1; m <= 8; ++m) begin
      en = 0;
      limit = 8'(m + 2);
      #1;
      `checkh(y3, 8'd0);
      en = 1;
      #1;
      `checkh(y3, limit);
      `checkh(z3, (limit * 8'd3) ^ 8'h59);
      `checkh(q3, 8'(2 * ((limit * 8'd3) ^ 8'h59)));
    end
  end

  // Test: the process reads a net in a loop, computed from a variable it does not write
  logic [7:0] d7[100];
  logic [7:0] e7;
  logic [7:0] acc7;
  logic [7:0] o7;
  wire [7:0] w7 = e7 ^ 8'h3c;
  always_comb begin
    acc7 = 0;
    for (int i = 0; i < 100; ++i) acc7 = acc7 + (d7[i] ^ w7);
    o7 = acc7;
  end

  initial begin
    for (int m = 0; m < 4; ++m) begin
      logic [7:0] expected;
      expected = 0;
      e7 = 8'(m * 91 + 5);
      for (int i = 0; i < 100; ++i) begin
        d7[i] = 8'(i * 7 + m);
        expected = expected + (8'(i * 7 + m) ^ 8'(e7 ^ 8'h3c));
      end
      #1;
      `checkh(o7, expected);
    end
  end

  // Test: an array with a whole-array default and an element override, read through a
  // chain of nets computed from its elements
  localparam int N = 70;
  logic [32:0] seed;
  logic [32:0] base;
  // verilator lint_off UNOPTFLAT
  wire [32:0] x[N+3:3];
  logic [32:0] u[N+3:3];
  // verilator lint_on UNOPTFLAT
  assign x[N+3] = base;
  always_comb begin
    u = x;
    u[N+3] = seed;
  end
  for (genvar k = N + 2; k >= 3; --k) begin : g_x
    assign x[k] = (u[k+1] ^ (33'h1000_007c3 + 33'(k))) + 33'd23;
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      logic [32:0] expected;
      seed = 33'h1abcd_ef12 + 33'(m * m * 23);
      base = ~seed;
      #1;
      expected = seed;
      for (int k = N + 3; k >= 3; --k) begin
        `checkh(u[k], expected);
        expected = (expected ^ (33'h1000_007c3 + 33'(k - 1))) + 33'd23;
      end
    end
  end

  // Test: as above, but each element is computed from an element written before it, so
  // only the overridden element is written after a read computed from it
  logic [32:0] seed2;
  logic [32:0] base2;
  // verilator lint_off UNOPTFLAT
  wire [32:0] x2[N:0];
  logic [32:0] u2[N:0];
  // verilator lint_on UNOPTFLAT
  assign x2[0] = base2;
  always_comb begin
    u2 = x2;
    u2[0] = seed2;
  end
  for (genvar k = 1; k <= N; ++k) begin : g_x2
    assign x2[k] = (u2[k-1] ^ (33'h1000_007c3 + 33'(k))) + 33'd23;
  end

  initial begin
    for (int m = 0; m < 8; ++m) begin
      logic [32:0] expected;
      seed2 = 33'h0dcba_9876 + 33'(m * m * 29);
      base2 = ~seed2;
      #1;
      expected = seed2;
      for (int k = 0; k <= N; ++k) begin
        `checkh(u2[k], expected);
        expected = (expected ^ (33'h1000_007c3 + 33'(k + 1))) + 33'd23;
      end
    end
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
