// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define check_le(gotv,maxv) do if ((gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp<=%0d\n", `__FILE__,`__LINE__, (gotv), (maxv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// The range of each element of an array chosen by the element of the same row of a selector
// array: each row is a chain of its own, its branch taken as often as its share of the
// solutions (IEEE 1800-2023 18.5.9), here 10, 20 and 40 of 70, the selector's last value
// excluded by its own constraint. Of more bits than UniGen2 samples, so spread.
class Rows;
  rand bit [1:0] sel[80];
  rand bit [15:0] arr[80];
  constraint c_dom {foreach (sel[i]) sel[i] inside {[0 : 2]};}
  constraint c_row {
    foreach (arr[i]) {
      if (sel[i] == 0) arr[i] inside {[0 : 9]};
      else if (sel[i] == 1) arr[i] inside {[10 : 29]};
      else arr[i] inside {[100 : 139]};
    }
  }
endclass

// The same with two constraints on the row in a branch, which take the values of both, here
// 5, 20 and 40 of 65
class TwoInBranch;
  rand bit [1:0] sel[20];
  rand bit [15:0] arr[20];
  constraint c_dom {
    foreach (sel[i]) {
      sel[i] inside {[0 : 2]};
    }
  }
  constraint c_row {
    foreach (arr[i]) {
      if (sel[i] == 0) {
        arr[i] inside {[0 : 9]};
        arr[i] inside {[5 : 20]};
      } else
      if (sel[i] == 1) {arr[i] inside {[10 : 29]};} else {arr[i] inside {[100 : 139]};}
    }
  }
endclass

// The same with the selector declared in a base class, and the array of the rows in another
class RowSel;
  rand bit [1:0] sel[8];
  constraint c_dom {
    foreach (sel[i]) {
      sel[i] inside {[0 : 2]};
    }
  }
endclass

class RowArr extends RowSel;
  rand bit [15:0] arr[8];
endclass

class RowsOfBase extends RowArr;
  constraint c_row {
    foreach (arr[i]) {
      if (sel[i] == 0) {
        arr[i] inside {[0 : 9]};
      } else
      if (sel[i] == 1) {arr[i] inside {[10 : 29]};} else {arr[i] inside {[100 : 139]};}
    }
  }
endclass

module t;
  localparam int N = 300;
  // Shares of each branch, in 70ths
  int share[3] = '{10, 20, 40};
  initial begin
    automatic Rows o = new;
    int marg[3];
    int pair0[3][3];
    int pairNext[3][3];
    real chi;
    // The arrays declared in base classes, alone
    if ($test$plusargs("base")) begin
      automatic RowsOfBase b = new;
      int based[3];
      for (int n = 0; n < N; ++n) begin
        if (b.randomize() != 1) `stop;
        foreach (b.sel[i]) begin
          `check_le(b.sel[i], 2);
          case (b.sel[i])
            0: `check_le(b.arr[i], 9)
            1: `check_range(b.arr[i], 10, 29)
            default: `check_range(b.arr[i], 100, 139)
          endcase
          ++based[b.sel[i]];
        end
      end
      // Chi-square against 10, 20 and 40 of 70, 2 degrees of freedom: p = 0.001 at 13.82
      chi = 0;
      foreach (based[k]) begin
        automatic real e = real'(N) * 8 * share[k] / 70.0;
        chi += (based[k] - e) * (based[k] - e) / e;
      end
      if (chi > 13.82) begin
        $write("%%Error: base-class row chain branch counts %p, chi-square %0.2f\n", based, chi);
        `stop;
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
    // The second class alone, so its solver checks are counted apart
    if ($test$plusargs("two")) begin
      automatic TwoInBranch t = new;
      int two[3];
      for (int n = 0; n < N; ++n) begin
        if (t.randomize() != 1) `stop;
        foreach (t.sel[i]) begin
          `check_le(t.sel[i], 2);
          case (t.sel[i])
            0: `check_range(t.arr[i], 5, 9)
            1: `check_range(t.arr[i], 10, 29)
            default: `check_range(t.arr[i], 100, 139)
          endcase
          ++two[t.sel[i]];
        end
      end
      // Chi-square against 5, 20 and 40 of 65, 2 degrees of freedom: p = 0.001 at 13.82
      chi = 0;
      foreach (two[k]) begin
        automatic real e = real'(N) * 20 * (k == 0 ? 5 : k == 1 ? 20 : 40) / 65.0;
        chi += (two[k] - e) * (two[k] - e) / e;
      end
      if (chi > 13.82) begin
        $write("%%Error: two-constraint branch counts %p, chi-square %0.2f\n", two, chi);
        `stop;
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
    for (int n = 0; n < N; ++n) begin
      if (o.randomize() != 1) `stop;
      foreach (o.sel[i]) begin
        `check_le(o.sel[i], 2);
        case (o.sel[i])
          0: `check_le(o.arr[i], 9)
          1: `check_range(o.arr[i], 10, 29)
          default: `check_range(o.arr[i], 100, 139)
        endcase
        ++marg[o.sel[i]];
      end
      ++pair0[o.sel[0]][o.sel[41]];
      ++pairNext[o.sel[n % 79]][o.sel[n % 79 + 1]];
    end
    // Chi-square of the branches against their shares, 2 degrees of freedom: p = 0.001 at 13.82
    chi = 0;
    foreach (marg[k]) begin
      automatic real e = real'(N) * 80 * share[k] / 70.0;
      chi += (marg[k] - e) * (marg[k] - e) / e;
    end
    if (chi > 13.82) begin
      $write("%%Error: branch counts %p, chi-square %0.2f\n", marg, chi);
      `stop;
    end
    // Rows are independent: of pairs of rows, against the products of the shares, 8 degrees
    // of freedom: p = 0.001 at 26.12
    for (int m = 0; m < 2; ++m) begin
      chi = 0;
      foreach (pair0[a, b]) begin
        automatic real e = real'(N) * share[a] * share[b] / 4900.0;
        automatic int got = m != 0 ? pairNext[a][b] : pair0[a][b];
        chi += (got - e) * (got - e) / e;
      end
      if (chi > 26.12) begin
        $write("%%Error: pairs %0d, chi-square %0.2f\n", m, chi);
        `stop;
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
