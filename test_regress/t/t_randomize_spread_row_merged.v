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

// Row chains (see t_randomize_spread_row_drawn) of an object solved with the holder of its
// rand class handle, as it may be of a derived class: of a selector a dist draws, each row
// tied to its branch there too, also under a holder's holder; of one no dist draws, not.

class Cfg;
  rand int unsigned arr[12][20];
  rand bit [1:0] sel[12];
  constraint c_arr {
    foreach (arr[i, j])
    if (sel[i] == 3) arr[i][j] inside {7, 9, 11};
    else if (sel[i] == 1) arr[i][j] inside {[2500 : 2999]};
    else arr[i][j] < 6;
  }
  constraint c_sel {foreach (sel[i]) sel[i] dist {3 := 22, [1 : 2] := 28, 0 := 22};}
  function void check();
    foreach (arr[i, j]) begin
      case (sel[i])
        3: `checkd(arr[i][j] inside {7, 9, 11}, 1)
        1: `check_range(arr[i][j], 2500, 2999)
        default: `check_le(arr[i][j], 5)
      endcase
    end
  endfunction
endclass

class CfgSub extends Cfg;
  rand bit [3:0] x;
  constraint c_x {x < 10;}
endclass

// Of a selector whose only dist is under a conditional
class Undrawn;
  rand bit [1:0] sel[3];
  rand bit [32:0] v[3][4];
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
    end
  endfunction
endclass

class UndrawnSub extends Undrawn;
  rand bit [3:0] y;
  constraint c_y {y > 2;}
endclass

class Holder;
  rand Cfg cfg;
  rand Undrawn und;
  bit quiet;
  constraint c_quiet {quiet -> {foreach (cfg.sel[i]) !(cfg.sel[i] inside {[0 : 2]});}}
  function new;
    cfg = new;
  endfunction
endclass

// One object through two handles
class Twice;
  rand Cfg a;
  rand Cfg b;
endclass

class Top;
  rand Holder hd;
  function new;
    hd = new;
  endfunction
endclass

module t;
  localparam int N = 20;
  // Chi-square limit, p = 1e-5, of 3 degrees of freedom
  localparam real CHI3 = 25.90;
  localparam int SEL_WEIGHT[4] = '{22, 28, 28, 22};
  function automatic real chiSquare(int cnt[4], int total);
    real chi = 0;
    foreach (cnt[k]) begin
      const real expected = real'(total) * SEL_WEIGHT[k] / 100;
      chi += (cnt[k] - expected) ** 2 / expected;
    end
    return chi;
  endfunction

  initial begin
    Holder h;
    Top top;
    Twice tw;
    CfgSub sub;
    UndrawnSub usub;
    int cnt[4];
    int total;
    int ok;

    // Of the holder, the object of a derived class
    h = new;
    sub = new;
    h.cfg = sub;
    cnt = '{default: 0};
    total = 0;
    repeat (N) begin
      ok = h.randomize();
      `checkd(ok, 1)
      h.cfg.check();
      `check_le(sub.x, 9)
      foreach (sub.sel[i]) ++cnt[sub.sel[i]];
      total += $size(sub.sel);
    end
    if (chiSquare(cnt, total) > CHI3) `stop;

    // The holder's constraint leaves one value of every selector
    h.quiet = 1;
    for (int n = 0; n < 6; ++n) begin
      ok = h.randomize();
      `checkd(ok, 1)
      foreach (sub.sel[i]) `checkd(sub.sel[i], 3)
      foreach (sub.arr[i, j]) `checkd(sub.arr[i][j] inside {7, 9, 11}, 1)
    end
    h.quiet = 0;

    // A selector no dist draws, of an object of a derived class, its dist under a
    // conditional on and off
    usub = new;
    h.und = usub;
    repeat (4) begin
      usub.drawn = !usub.drawn;
      ok = h.randomize();
      `checkd(ok, 1)
      h.und.check();
      if (usub.drawn) foreach (usub.sel[i]) `check_le(usub.sel[i], 1)
    end

    // The handle to another object, to none, and back
    h.cfg = new;
    ok = h.randomize();
    `checkd(ok, 1)
    h.cfg.check();
    h.cfg = null;
    ok = h.randomize();
    `checkd(ok, 1)
    h.cfg = sub;
    ok = h.randomize();
    `checkd(ok, 1)
    h.cfg.check();

    // The selector's dist off
    sub.c_sel.constraint_mode(0);
    repeat (2) begin
      ok = h.randomize();
      `checkd(ok, 1)
      h.cfg.check();
    end
    sub.c_sel.constraint_mode(1);

    // One object through two handles
    tw = new;
    tw.a = sub;
    tw.b = sub;
    repeat (3) begin
      ok = tw.randomize();
      `checkd(ok, 1)
      sub.check();
    end

    // Of a holder's holder
    top = new;
    top.hd.cfg = sub;
    cnt = '{default: 0};
    total = 0;
    repeat (N) begin
      ok = top.randomize();
      `checkd(ok, 1)
      top.hd.cfg.check();
      foreach (sub.sel[i]) ++cnt[top.hd.cfg.sel[i]];
      total += $size(top.hd.cfg.sel);
    end
    if (chiSquare(cnt, total) > CHI3) `stop;

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
