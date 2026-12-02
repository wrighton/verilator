// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// Constraints that a drawn selector chooses for the elements: with a condition on state, a dist of
// each element, a second constraint, or bounds on state; also with the selector's dist off

// State the constraints read
class Cfg;
  bit b;
  bit [15:0] lo, hi;
endclass

class Cls;
  Cfg cfg;
  rand int sel;
  rand bit [15:0] arr[90];
  constraint c_sel {sel dist {1 := 2, 2 := 1, 3 := 4};}
  constraint c_legal {sel inside {1, 2, 3};}
  constraint c_arr {
    // (b) elements with a dist of two ranges
    if (sel == 1) foreach (arr[i]) arr[i] dist {[20:69] :/ 1, [300:349] :/ 3};
    else if (sel == 2) foreach (arr[i]) arr[i] inside {[200:299]};
    // (a) a condition on state inside
    else foreach (arr[i]) {
      if (cfg.b) arr[i] inside {[6000:9999]};
      else arr[i] inside {[4000:5999]};
    }
  }
  // (c) a second block limiting the same elements for one selector value
  constraint c_arr2 {if (sel == 2) foreach (arr[i]) arr[i] <= 249;}
endclass

// (d) a selector whose dist can be switched off, constraints of constant ranges
class Two;
  rand int sel;
  rand bit [15:0] arr[90];
  constraint c_sel {sel dist {1 := 3, 2 := 2, 3 := 1};}
  constraint c_legal {sel inside {1, 2, 3};}
  constraint c_arr {
    if (sel == 1) foreach (arr[i]) arr[i] inside {[40:69]};
    else if (sel == 2) foreach (arr[i]) arr[i] inside {[700:749]};
    else foreach (arr[i]) arr[i] inside {[2000:6999]};
  }
endclass

// (e) a selector without a dist; a range whose bounds are state of Cfg
class Three;
  Cfg cfg;
  rand int sel;
  rand bit [15:0] arr[90];
  constraint c_legal {sel inside {1, 2, 3};}
  constraint c_arr {
    if (sel == 1) foreach (arr[i]) arr[i] inside {[cfg.lo : cfg.hi]};
    else if (sel == 2) foreach (arr[i]) arr[i] inside {[700:799]};
    else foreach (arr[i]) arr[i] inside {[2000:2999]};
  }
endclass

module t;
  localparam int N = 140;

  Cls obj;
  Two two;
  Three three;
  int count[4];
  int low, high;
  int quart[5][4];  // Quarters of [20:69], [300:349], [4000:5999], [6000:9999], [200:249]

  task automatic add(int r, int base, int size, bit [15:0] v);
    quart[r][(int'(v) - base) * 4 / size]++;
  endtask

  // What the selector's value and the state allow an element
  function automatic bit allowed(int sel, bit [15:0] v);
    case (sel)
      1: return (v >= 20 && v <= 69) || (v >= 300 && v <= 349);
      2: return v >= 200 && v <= 249;
      3: return obj.cfg.b ? (v >= 6000 && v <= 9999) : (v >= 4000 && v <= 5999);
      default: return 0;
    endcase
  endfunction

  task automatic draw();
    if (obj.randomize() != 1) `stop;
    if (!(obj.sel inside {1, 2, 3})) `stop;
    count[obj.sel]++;
    foreach (obj.arr[i]) begin
      if (!allowed(obj.sel, obj.arr[i])) `stop;
      if (obj.sel == 1) begin
        if (obj.arr[i] < 300) begin
          ++low;
          add(0, 20, 50, obj.arr[i]);
        end else begin
          ++high;
          add(1, 300, 50, obj.arr[i]);
        end
      end
      if (obj.sel == 2) add(4, 200, 50, obj.arr[i]);
      if (obj.sel == 3) begin
        if (obj.cfg.b) add(3, 6000, 4000, obj.arr[i]);
        else add(2, 4000, 2000, obj.arr[i]);
      end
    end
  endtask

  // Chi-square, 2 degrees of freedom; a correct draw exceeds 27.6 with probability 1e-6
  task automatic check_sel();
    real chi, e;
    real w[4];
    w = '{0, 2.0 / 7, 1.0 / 7, 4.0 / 7};
    chi = 0;
    for (int s = 1; s <= 3; ++s) begin
      e = N * w[s];
      chi += (count[s] - e) * (count[s] - e) / e;
    end
    if (chi > 27.6) begin
      $write("%%Error: selector chi=%f counts=%p\n", chi, count);
      `stop;
    end
    count = '{0, 0, 0, 0};
  endtask

  initial begin
    real e, chi;
    obj = new;
    obj.cfg = new;
    // (a) the state changes between the calls
    for (int n = 0; n < N; ++n) begin
      obj.cfg.b = n[0];
      draw();
    end
    check_sel();
    // (b) the share of the two ranges, 1 : 3
    // Chi-square, 1 degree of freedom; a correct draw exceeds 24.0 with probability 1e-6
    e = (low + high) / 4.0;
    chi = (low - e) * (low - e) / e + (high - 3 * e) * (high - 3 * e) / (3 * e);
    if (chi > 24.0) begin
      $write("%%Error: low=%0d high=%0d\n", low, high);
      `stop;
    end
    // Elements spread over each range
    // Chi-square, 3 degrees of freedom; a correct draw exceeds 30.7 with probability 1e-6
    for (int r = 0; r < 5; ++r) begin
      real q;
      q = quart[r].sum() / 4.0;
      chi = 0;
      for (int k = 0; k < 4; ++k) chi += (quart[r][k] - q) * (quart[r][k] - q) / q;
      if (chi > 30.7) begin
        $write("%%Error: range %0d quarters %p chi=%f\n", r, quart[r], chi);
        `stop;
      end
    end
    // (d) the selector's dist off: legal values, and nearly always the value with
    // nearly all solutions (3: 5000 values per element against 30 and 50)
    two = new;
    two.c_sel.constraint_mode(0);
    for (int n = 0; n < N; ++n) begin
      if (two.randomize() != 1) `stop;
      if (!(two.sel inside {1, 2, 3})) `stop;
      foreach (two.arr[i])
        if (!(two.sel == 1 ? two.arr[i] inside {[40:69]}
              : two.sel == 2 ? two.arr[i] inside {[700:749]} : two.arr[i] inside {[2000:6999]}))
          `stop;
      count[two.sel]++;
    end
    if (count[3] < N - 7) begin
      $write("%%Error: dist off counts=%p\n", count);
      `stop;
    end
    // (e) a range whose bounds are state, in a class without the selector's dist;
    // the state changes between the calls
    three = new;
    three.cfg = obj.cfg;
    for (int n = 0; n < N; ++n) begin
      three.cfg.lo = n < N / 2 ? 16'd300 : 16'd500;
      three.cfg.hi = n < N / 2 ? 16'd339 : 16'd520;
      if (three.randomize() != 1) `stop;
      if (!(three.sel inside {1, 2, 3})) `stop;
      foreach (three.arr[i])
        if (!(three.sel == 1 ? three.arr[i] inside {[three.cfg.lo : three.cfg.hi]}
              : three.sel == 2 ? three.arr[i] inside {[700:799]}
              : three.arr[i] inside {[2000:2999]}))
          `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
