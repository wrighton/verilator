// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_le(gotv,maxv) do if ((gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp<=%0d\n", `__FILE__,`__LINE__, (gotv), (maxv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

typedef enum {
  L0,
  L1,
  L2,
  L3
} level_e;

// Row chains of two-dimensional arrays (see t_randomize_spread_row_2d) whose selector, drawn
// by its dist (IEEE 1800-2023 18.5.3), is constrained otherwise too: each row takes the
// branch of the value drawn from the solutions of all the constraints in force. Of more bits
// than UniGen2 samples, so spread.

// By a constraint of its own, which may be turned off
class Hard;
  rand level_e level[7];
  rand int amount[7][0:4];
  constraint c_l0 {foreach (level[i]) level[i] inside {L0};}
  constraint c_level {
    foreach (level[i]) level[i] dist {L0 := 30, L1 := 40, L2 := 25, L3 := 5};
  }
  constraint c_amount {
    foreach (amount[t, k]) {
      if (level[t] == L0) amount[t][k] == 0;
      else if (level[t] == L1) amount[t][k] inside {[1 : 10]};
      else if (level[t] == L2) amount[t][k] inside {[11 : 40]};
      else amount[t][k] dist {[41 : 2000] :/ 10, [10 : 20] :/ 90};
    }
  }
  function void check();
    foreach (amount[t, k]) begin
      case (level[t])
        L0: `checkd(amount[t][k], 0)
        L1: `check_range(amount[t][k], 1, 10)
        L2: `check_range(amount[t][k], 11, 40)
        default: if (!(amount[t][k] inside {[10 : 20], [41 : 2000]})) `stop;
      endcase
    end
  endfunction
endclass

// By a conditional on state of the holder of its object, through its handle, the object
// solved with the holder's as it may be of a derived class
class Cfg;
  rand bit [1:0] mode[0:4];
  rand bit [32:0] gap[0:4][7];
  constraint c_mode {foreach (mode[i]) mode[i] dist {0 := 1, 1 := 2, [2 : 3] :/ 3};}
  constraint c_gap {
    foreach (gap[t, k]) {
      if (mode[t] == 0) gap[t][k] == 0;
      else if (mode[t] == 1) gap[t][k] inside {[1 : 99]};
      else gap[t][k] inside {[1000 : 2000]};
    }
  }
  function void check();
    foreach (gap[t, k]) begin
      case (mode[t])
        0: `checkd(gap[t][k], 0)
        1: `check_range(gap[t][k], 1, 99)
        default: `check_range(gap[t][k], 1000, 2000)
      endcase
    end
  endfunction
endclass

class CfgSub extends Cfg;
  rand bit [3:0] x;
  constraint c_x {x < 10;}
endclass

class Holder;
  rand Cfg cfg;
  bit quiet;
  constraint c_quiet {
    if (quiet) {
      foreach (cfg.mode[i]) cfg.mode[i] == 0;
    }
  }
  function new;
    cfg = new;
  endfunction
endclass

// By another variable it equals
class Mirror;
  rand level_e level[6];
  rand level_e copy[6];
  rand bit [62:0] amount[6][3:0];
  constraint c_level {
    foreach (level[i]) level[i] dist {L0 := 30, L1 := 40, L2 := 25, L3 := 5};
  }
  constraint c_copy {foreach (copy[i]) copy[i] == level[i];}
  constraint c_amount {
    foreach (amount[t, k]) {
      if (level[t] == L0) amount[t][k] == 0;
      else if (level[t] == L1) amount[t][k] inside {[1 : 10]};
      else amount[t][k] inside {[50 : 120]};
    }
  }
  function void check();
    foreach (level[i]) if (copy[i] != level[i]) `stop;
    foreach (amount[t, k]) begin
      case (level[t])
        L0: `checkd(amount[t][k], 0)
        L1: `check_range(amount[t][k], 1, 10)
        default: `check_range(amount[t][k], 50, 120)
      endcase
    end
  endfunction
endclass

// By a second row chain; of rows each tied to its branch, whatever their number
class Shared #(
    int ROWS = 6
);
  rand bit [1:0] sel[ROWS];
  rand bit [30:0] a[ROWS][5];
  rand bit [12:0] b[ROWS][3];
  constraint c_sel {foreach (sel[i]) sel[i] dist {0 := 2, 1 := 1, 2 := 1};}
  constraint c_a {
    foreach (a[t, k]) {
      if (sel[t] == 0) a[t][k] inside {[0 : 9]};
      else a[t][k] inside {[200 : 250]};
    }
  }
  constraint c_b {
    foreach (b[t, k]) {
      if (sel[t] == 2) b[t][k] == 77;
      else b[t][k] inside {[1000 : 2000]};
    }
  }
  function void check();
    foreach (sel[t]) if (sel[t] == 3) `stop;
    foreach (a[t, k]) begin
      if (sel[t] == 0) begin
        `check_le(a[t][k], 9)
      end else begin
        `check_range(a[t][k], 200, 250)
      end
    end
    foreach (b[t, k]) begin
      if (sel[t] == 2) begin
        `checkd(b[t][k], 77)
      end else begin
        `check_range(b[t][k], 1000, 2000)
      end
    end
  endfunction
endclass

// Of a selector whose only dist is under a conditional
class Undrawn;
  rand bit [1:0] sel[5];
  rand bit [32:0] v[5][8];
  bit drawn;
  constraint c_sel {foreach (sel[i]) if (drawn) sel[i] dist {0 := 1, 1 := 3};}
  constraint c_v {
    foreach (v[t, k]) {
      if (sel[t] == 0) v[t][k] < 10;
      else v[t][k] inside {[301 : 500]};
    }
  }
  function void check();
    foreach (v[t, k]) begin
      if (sel[t] == 0) begin
        `check_le(v[t][k], 9)
      end else begin
        `check_range(v[t][k], 301, 500)
      end
      if (drawn && sel[t] > 1) `stop;
    end
  endfunction
endclass

module t;
  localparam int N = 30;
  // Chi-square limits, p = 1e-5, of 3 and 2 degrees of freedom
  localparam real CHI3 = 25.90;
  localparam real CHI2 = 23.03;
  localparam int SPEED_WEIGHT[4] = '{30, 40, 25, 5};
  localparam int MODE_WEIGHT[4] = '{2, 4, 3, 3};
  localparam int SEL_WEIGHT[3] = '{2, 1, 1};
  // Chi-square of counts cnt of total draws against weights
  function automatic real chiSquare(int cnt[], int weight[], int total);
    int sum = 0;
    real chi = 0;
    foreach (weight[k]) sum += weight[k];
    foreach (cnt[k]) begin
      automatic real e = real'(total) * weight[k] / sum;
      chi += (cnt[k] - e) * (cnt[k] - e) / e;
    end
    return chi;
  endfunction

  initial begin
    automatic Hard o = new;
    int cnt[4];
    real chi;
    for (int n = 0; n < 3 * N; ++n) begin
      // Off for the middle third, when the dist draws every level
      o.c_l0.constraint_mode(n < N || n >= 2 * N);
      if (o.randomize() != 1) `stop;
      o.check();
      foreach (o.level[t]) begin
        if (o.c_l0.constraint_mode()) begin
          if (o.level[t] != L0) `stop;
        end else begin
          ++cnt[o.level[t]];
        end
      end
    end
    chi = chiSquare(cnt, SPEED_WEIGHT, N * 7);
    if (chi > CHI3) begin
      $write("%%Error: Hard level counts %p, chi-square %0.2f\n", cnt, chi);
      `stop;
    end
  end

  initial begin
    automatic Holder h = new;
    int cnt[4];
    real chi;
    for (int n = 0; n < N; ++n) begin
      h.quiet = n % 2 != 0;
      if (h.randomize() != 1) `stop;
      h.cfg.check();
      foreach (h.cfg.mode[t]) begin
        if (h.quiet) begin
          if (h.cfg.mode[t] != 0) `stop;
        end else begin
          ++cnt[h.cfg.mode[t]];
        end
      end
    end
    chi = chiSquare(cnt, MODE_WEIGHT, N / 2 * 5);
    if (chi > CHI3) begin
      $write("%%Error: Cfg mode counts %p, chi-square %0.2f\n", cnt, chi);
      `stop;
    end
  end

  initial begin
    automatic Mirror o = new;
    int cnt[4];
    real chi;
    for (int n = 0; n < N; ++n) begin
      if (o.randomize() != 1) `stop;
      o.check();
      foreach (o.level[t]) ++cnt[o.level[t]];
    end
    chi = chiSquare(cnt, SPEED_WEIGHT, N * 6);
    if (chi > CHI3) begin
      $write("%%Error: Mirror level counts %p, chi-square %0.2f\n", cnt, chi);
      `stop;
    end
  end

  initial begin
    automatic Shared #(6) o6 = new;
    automatic Shared #(24) o24 = new;
    int cnt[3];
    real chi;
    for (int n = 0; n < N; ++n) begin
      if (o6.randomize() != 1) `stop;
      o6.check();
      foreach (o6.sel[t]) ++cnt[o6.sel[t]];
      if (o24.randomize() != 1) `stop;
      o24.check();
      foreach (o24.sel[t]) ++cnt[o24.sel[t]];
    end
    chi = chiSquare(cnt, SEL_WEIGHT, N * 30);
    if (chi > CHI2) begin
      $write("%%Error: Shared sel counts %p, chi-square %0.2f\n", cnt, chi);
      `stop;
    end
  end

  initial begin
    automatic Undrawn o = new;
    for (int n = 0; n < 10; ++n) begin
      o.drawn = n % 2 != 0;
      if (o.randomize() != 1) `stop;
      o.check();
    end
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
