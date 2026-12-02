// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The free selector of each row picks one of four ranges of the same size for the row's elements
class Cls;
  rand bit [11:0] arr[61][2];
  rand bit [1:0] sel[61];
  constraint c_cond {
    foreach (arr[i, j]) {
      if (sel[i] < 1) {
        arr[i][j] >= 50 && arr[i][j] <= 79;
      } else if (sel[i] < 2) {
        arr[i][j] >= 300 && arr[i][j] <= 329;
      } else if (sel[i] < 3) {
        arr[i][j] >= 1000 && arr[i][j] <= 1029;
      } else {
        arr[i][j] >= 3000 && arr[i][j] <= 3029;
      }
    }
  }
endclass

// The selector's own constraints, to be switched off
class Sub extends Cls;
  constraint c_sel {foreach (sel[i]) sel[i] < 3;}
  constraint c_dist {foreach (sel[i]) sel[i] dist {0 := 1, 1 := 2, 2 := 4};}
endclass

module t;
  localparam int N = 120;
  // Chi-square with 183 degrees of freedom. The draw is not exactly uniform: 24 seeds gave 195 to
  // 359, and without the chains 1168 to 1954.
  localparam real LIMIT = 600.0;

  function automatic bit inRange(bit [1:0] sel, bit [11:0] v);
    case (sel)
      0: return v >= 50 && v <= 79;
      1: return v >= 300 && v <= 329;
      2: return v >= 1000 && v <= 1029;
      default: return v >= 3000 && v <= 3029;
    endcase
  endfunction

  initial begin
    Cls c;
    Sub s;
    int count[61][4];
    int outside;
    int ok;
    int threes;
    real chisq;
    c = new;
    s = new;

    // The free selector takes each of its four values, and the rows are spread over them
    count = '{default: '{default: 0}};
    for (int n = 0; n < N; n++) begin
      ok = c.randomize();
      `checkd(ok, 1);
      foreach (c.arr[i, j]) `checkd(inRange(c.sel[i], c.arr[i][j]), 1);
      foreach (c.sel[i]) count[i][c.sel[i]]++;
    end
    chisq = 0.0;
    foreach (count[i, k]) chisq += (count[i][k] - N / 4.0) ** 2 / (N / 4.0);
    `checkd(chisq < LIMIT, 1);

    // Without the dist: still legal
    s.c_dist.constraint_mode(0);
    for (int n = 0; n < 20; n++) begin
      ok = s.randomize();
      `checkd(ok, 1);
      foreach (s.sel[i]) `checkd(s.sel[i] < 3, 1);
      foreach (s.arr[i, j]) `checkd(inRange(s.sel[i], s.arr[i][j]), 1);
    end

    // Without the selector's own constraint too: it takes the value 3, the conditions hold
    s.c_sel.constraint_mode(0);
    threes = 0;
    for (int n = 0; n < 20; n++) begin
      ok = s.randomize();
      `checkd(ok, 1);
      foreach (s.arr[i, j]) `checkd(inRange(s.sel[i], s.arr[i][j]), 1);
      foreach (s.sel[i]) threes += int'(s.sel[i] == 3);
    end
    `checkd(threes > 0, 1);

    // Without the conditional constraint: the elements are free of their rows' ranges
    s.c_sel.constraint_mode(1);
    s.c_dist.constraint_mode(1);
    s.c_cond.constraint_mode(0);
    outside = 0;
    for (int n = 0; n < 20; n++) begin
      ok = s.randomize();
      `checkd(ok, 1);
      foreach (s.sel[i]) `checkd(s.sel[i] < 3, 1);
      foreach (s.arr[i, j]) outside += int'(!inRange(s.sel[i], s.arr[i][j]));
    end
    `checkd(outside > 0, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
