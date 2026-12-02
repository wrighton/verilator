// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// The branch of row r is chosen by sel[r]; lo() and hi() give its range
virtual class Base #(
    type T = int,
    int ROWS = 1,
    int COLS = 1
);
  rand bit [2:0] sel[ROWS];
  rand T arr[ROWS][COLS];
  int cnt[8];  // Rows of each value of sel
  pure virtual function longint lo(bit [2:0] b);
  pure virtual function longint hi(bit [2:0] b);
  function void next();
    automatic int ok = this.randomize();
    `checkd(ok, 1)
    foreach (arr[r]) begin
      ++cnt[sel[r]];
      foreach (arr[r][c]) `check_range(longint'(arr[r][c]), lo(sel[r]), hi(sel[r]))
    end
  endfunction
endclass

// One foreach of two indices; the same number of solutions in both branches
class Cls1 extends Base #(int, 6, 7);
  constraint c_arr {
    foreach (arr[r, c])
    if (sel[r] >= 4) arr[r][c] inside {[-3000 : -2981]};
    else arr[r][c] inside {[-9 : 10]};
  }
  virtual function longint lo(bit [2:0] b);
    return b[2] ? -3000 : -9;
  endfunction
  virtual function longint hi(bit [2:0] b);
    return lo(b) + 19;
  endfunction
endclass

// Nested foreach; one branch allows one value
class Cls2 extends Base #(bit signed [55:0], 10, 2);
  constraint c_arr {
    foreach (arr[r]) {
      foreach (arr[r][c]) {
        if (sel[r] inside {0, [2 : 4], [6 : 7]}) {arr[r][c] == -56'sd99_000_000_000;}
        else {arr[r][c] inside {56'sd5, 56'sd6};}
      }
    }
  }
  virtual function longint lo(bit [2:0] b);
    return b == 1 || b == 5 ? 5 : -64'd99_000_000_000;
  endfunction
  virtual function longint hi(bit [2:0] b);
    return b == 1 || b == 5 ? 6 : -64'd99_000_000_000;
  endfunction
endclass

// Nested foreach; selector with a dist
class Cls3 extends Base #(byte unsigned, 9, 4);
  constraint c_sel {foreach (sel[r]) sel[r] dist {1 := 5, 3 := 2, 4 := 4, 6 := 3};}
  constraint c_arr {
    foreach (arr[r])
    foreach (arr[r][c])
    if (sel[r] < 3) arr[r][c] == 8'd200;
    else if (sel[r] != 4) arr[r][c] < 8'd3;
    else arr[r][c] inside {[8'd10 : 8'd190]};
  }
  virtual function longint lo(bit [2:0] b);
    return b == 1 ? 200 : b == 4 ? 10 : 0;
  endfunction
  virtual function longint hi(bit [2:0] b);
    return b == 1 ? 200 : b == 4 ? 190 : 2;
  endfunction
endclass

module t;
  localparam int N = 60;
  localparam real CHI3 = 25.90;  // Chi-square limit at 1e-5, 3 degrees

  initial begin
    automatic Cls1 c1 = new;
    automatic Cls2 c2 = new;
    automatic Cls3 c3 = new;
    automatic int weight[4] = '{5, 2, 4, 3};
    automatic int value[4] = '{1, 3, 4, 6};
    automatic real chi = 0;
    automatic int rest = N * 9;
    repeat (N) begin
      c1.next();
      c2.next();
      c3.next();
    end

    foreach (c1.cnt[b]) if (c1.cnt[b] == 0) `stop;
    foreach (c2.cnt[b]) if (c2.cnt[b] == 0) `stop;

    foreach (weight[i]) begin
      automatic real e = real'(N * 9 * weight[i]) / 14;
      chi += (c3.cnt[value[i]] - e) ** 2 / e;
      rest -= c3.cnt[value[i]];
    end
    `checkd(rest, 0)
    if (chi > CHI3) begin
      $write("%%Error: Counts %p, chi-square %0.2f\n", c3.cnt, chi);
      `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
