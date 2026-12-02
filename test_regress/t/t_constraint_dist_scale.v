// DESCRIPTION: Verilator: Weighted dist draws over an array whose size is given at runtime
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(got, exp) do if ((got) !== (exp)) begin $write("%%Error: %s:%0d: got=%0d exp=%0d\n", `__FILE__, `__LINE__, (got), (exp)); `stop; end while (0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// Each element weighs 0 against 1 to 9 as 1 to 3, and differs from the one before, so 0,
// which cannot follow 0, takes a fifth of the elements
class Chain;
  rand bit [7:0] v[];
  constraint c {
    foreach (v[i]) v[i] dist {8'd0 :/ 1, [8'd1 : 8'd9] :/ 3};
    foreach (v[i]) if (i > 0) v[i] != v[i-1];
  }
endclass

module t;
  initial begin
    automatic Chain obj = new;
    int elements, zeros, tolerance, ok;
    if (!$value$plusargs("elements=%d", elements)) elements = 250;
    obj.v = new[elements];
    obj.srandom(5);
    ok = obj.randomize();
    `checkd(ok, 1);
    zeros = 0;
    foreach (obj.v[i]) begin
      zeros += int'(obj.v[i] == 8'd0);
      `checkd((obj.v[i] <= 8'd9), 1'b1);
      if (i > 0) `checkd((obj.v[i] != obj.v[i-1]), 1'b1);
    end
    // Over five standard deviations
    tolerance = 2 * int'($sqrt(real'(elements)));
    `check_range(zeros, elements / 5 - tolerance, elements / 5 + tolerance)
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
