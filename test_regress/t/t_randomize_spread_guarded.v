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

// Elements whose ranges a random selector chooses, each branch with as many solutions
class Even;
  rand bit [3:0] sel;
  rand int arr[100];
  constraint c_sel {sel inside {[0 : 3]};}
  constraint c_arr {
    if (sel == 0) foreach (arr[i]) arr[i] inside {[0 : 9]};
    else if (sel == 1) foreach (arr[i]) arr[i] inside {[11 : 20]};
    else if (sel inside {[2 : 2]}) foreach (arr[i]) arr[i] inside {[100 : 108]} || arr[i] == 7;
    else foreach (arr[i]) arr[i] inside {[1000 : 1009]};
  }
endclass

// One branch with far more solutions, so nearly all of them (IEEE 1800-2023 18.5.10)
class Uneven;
  rand bit [1:0] sel;
  rand int arr[100];
  constraint c_sel {sel inside {[0 : 1]};}
  constraint c_arr {
    if (sel == 0) foreach (arr[i]) arr[i] inside {[0 : 1]};
    else foreach (arr[i]) arr[i] inside {[0 : 99]};
  }
endclass

// A branch item narrowing the selector, so its values taking the branch are not those of the
// condition alone: spread as other constraints, not tied by the branches' shares
class OnSelector;
  rand bit [7:0] s;
  rand bit [3:0] a[70];
  constraint c {
    if (s < 128) {
      s > 125;
      foreach (a[i]) a[i] < 15;
    }
    else {
      foreach (a[i]) a[i] < 15;
    }
  }
endclass

// A branch variable an inline constraint relates to another: not counted either
class WithCoupled;
  rand bit [1:0] sel;
  rand bit [3:0] x;
  rand bit [3:0] y;
  rand bit [1:0] arr[70];
  constraint c {
    if (sel == 0) {
      x < 4;
      foreach (arr[i]) arr[i] inside {[0 : 1]};
    }
    else {
      foreach (arr[i]) arr[i] inside {[0 : 1]};
    }
  }
endclass

module t;
  initial begin
    Even e;
    Uneven u;
    OnSelector o;
    WithCoupled w;
    int ok;
    int low;
    int seen[4];
    e = new;
    u = new;
    o = new;
    repeat (100) begin
      ok = e.randomize();
      `checkd(ok, 1);
      ++seen[int'(e.sel)];
      foreach (e.arr[i]) begin
        case (e.sel)
          0: if (e.arr[i] < 0 || e.arr[i] > 9) `stop;
          1: if (e.arr[i] < 11 || e.arr[i] > 20) `stop;
          2: if ((e.arr[i] < 100 || e.arr[i] > 108) && e.arr[i] != 7) `stop;
          default: if (e.arr[i] < 1000 || e.arr[i] > 1009) `stop;
        endcase
      end
      ok = u.randomize();
      `checkd(ok, 1);
      `checkd(u.sel, 2'd1);
      foreach (u.arr[i]) if (u.arr[i] < 0 || u.arr[i] > 99) `stop;
    end
    // Each branch has a quarter of the solutions (IEEE 1800-2023 18.5.10)
    foreach (seen[s]) begin
      $display("seen[%0d] = %0d", s, seen[s]);
      `check_range(seen[s], 10, 45);
    end
    // 2 of its 130 values of s are below 128 (IEEE 1800-2023 18.5.10)
    low = 0;
    repeat (40) begin
      o = new;
      ok = o.randomize();
      `checkd(ok, 1);
      if (o.s < 8'd126) `stop;
      foreach (o.a[i]) if (o.a[i] > 4'd14) `stop;
      if (o.s < 8'd128) ++low;
    end
    if (low > 6) `stop;
    w = new;
    repeat (5) begin
      ok = w.randomize() with {x > y;};
      `checkd(ok, 1);
      if (w.x <= w.y) `stop;
      if (w.sel == 0 && w.x >= 4'd4) `stop;
    end
    $info("PASSED");
    $finish;
  end
endmodule
