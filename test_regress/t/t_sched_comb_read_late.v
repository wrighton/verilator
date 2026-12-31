// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An always_comb that may read what it writes later settles
module t;
  // verilator lint_off UNOPTFLAT
  // verilator lint_off ALWCOMBORDER
  // verilator lint_off LATCH
  logic [7:0] d = 1;
  string s = "0";

  // The read is of what the last run left, unless a variable written within an expression is 0
  int n;
  int x;
  logic [7:0] y;
  logic [7:0] z;
  always_comb begin
    x = 0;
    /* verilator unroll_disable */
    for (int i = 0; i < 200; ++i) begin
      if (i == 199) y = z;
      n = $sscanf(s, "%d", x);
      if (x == 0) z = d;
    end
    z = d + 8'd1;
  end

  // One element is written before another is read, which is written last
  logic [7:0] elems[3];
  logic [7:0] elem;
  always_comb begin
    elems[0] = d;
    elem = elems[1] ^ elems[0];
    elems[1] = d + 8'd3;
  end

  // verilator lint_on LATCH
  // verilator lint_on ALWCOMBORDER
  // verilator lint_on UNOPTFLAT

  // Static arguments keep their values between calls, which are once per change
  function void accumulate(output logic [7:0] sum, output logic [7:0] next, input logic [7:0] value);
    sum += value;
    next = sum + 8'd1;
  endfunction
  logic [7:0] sum;
  logic [7:0] next;
  always_comb accumulate(sum, next, d);
  function void shift(output logic [7:0] stages[2], input logic [7:0] value);
    stages[0] = stages[1];
    stages[1] = value;
  endfunction
  logic [7:0] stages[2];
  always_comb shift(stages, d);

  // So does a variable passed by copy to an 'inout' argument, also an element of an array
  function automatic void add(inout logic [7:0] total, input logic [7:0] value);
    total += value;
  endfunction
  logic [7:0] total;
  logic [7:0] totals[3];
  always_comb add(total, d);
  always_comb begin
    add(totals[1], d);
    add(totals[1], 8'd1);
  end

  initial begin
    automatic logic [7:0] exp_sum;
    automatic logic [7:0] exp_total;
    automatic logic [7:0] exp_totals;
    automatic logic [7:0] last;
    #1;
    exp_sum = sum;
    exp_total = total;
    exp_totals = totals[1];
    for (int i = 0; i < 6; ++i) begin
      #1;
      last = d;
      d = d * 8'd5 + 8'd3;
      s = i % 2 == 0 ? "5" : "0";
      #1;
      `checkh(y, i % 2 == 0 ? d + 8'd1 : d);
      `checkh(elem, (d + 8'd3) ^ d);
      exp_sum += d;
      `checkh(sum, exp_sum);
      `checkh(next, exp_sum + 8'd1);
      `checkh(stages[0], last);
      `checkh(stages[1], d);
      exp_total += d;
      `checkh(total, exp_total);
      exp_totals += d + 8'd1;
      `checkh(totals[1], exp_totals);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
