// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A permutation of 2048 elements and a dist of other variables
class Perm;
  rand bit [11:0] w[2048];
  rand bit [7:0] p[64];
  constraint c_w {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 2047]};
  }
  constraint c_p {foreach (p[i]) p[i] dist {[0 : 15] :/ 90, [16 : 255] :/ 10};}
endclass

// A soft constraint on a variable a hard one equates to an element of a group
class Soft;
  rand bit [15:0] v[64];
  rand bit [15:0] x;
  constraint c_v {
    unique {v};
    foreach (v[i]) v[i] inside {[0 : 4095]};
    x == v[0];
  }
  constraint c_x {soft x == 7;}
endclass

// A permutation, and a soft constraint on variables ordered apart from it
class Order;
  rand bit [11:0] w[2048];
  rand bit [7:0] k;
  rand bit [7:0] y;
  constraint c_w {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 2047]};
  }
  constraint c_y {
    soft y == 9;
    solve k before y;
  }
endclass

// A dist of an expression of elements of a group, so of its component; the group large and full
// enough to be drawn but for the dist
class Expr;
  rand bit [7:0] w[33];
  constraint c_w {
    unique {w};
    foreach (w[i]) w[i] inside {[0 : 63]};
  }
  constraint c_d {(w[0] ^ w[1]) dist {[0 : 3] :/ 9, [4 : 255] :/ 1};}
endclass

module t;
  int randomize_result;

  initial begin
    automatic Perm po = new;
    automatic Soft so = new;
    automatic Order oo = new;
    automatic Expr eo = new;
    automatic int nex = 0;
    automatic int nlo = 0;
    // The groups of no soft constraint or dist are drawn, so the permutation takes far less
    // than the test's timeout, and the dist keeps its weights
    repeat (3) begin
      automatic bit seen[int];
      randomize_result = po.randomize();
      `checkd(randomize_result, 1);
      foreach (po.w[i]) begin
        `checkd(po.w[i] < 2048, 1);
        seen[int'(po.w[i])] = 1;
      end
      `checkd(seen.size(), 2048);
      foreach (po.p[i]) if (po.p[i] < 16) ++nlo;
    end
    // 9 in 10 of 192 below 16, within 5 sigma
    `checkd(nlo >= 152 && nlo <= 193, 1);
    // Those of a soft constraint's component are not, so it holds
    repeat (5) begin
      automatic bit seen[int];
      randomize_result = so.randomize();
      `checkd(randomize_result, 1);
      `checkd(so.x, 7);
      `checkd(so.v[0], 7);
      foreach (so.v[i]) seen[int'(so.v[i])] = 1;
      `checkd(seen.size(), 64);
    end
    // Nor are those of the variables of a solve before
    repeat (2) begin
      automatic bit seen[int];
      randomize_result = oo.randomize();
      `checkd(randomize_result, 1);
      `checkd(oo.y, 9);
      foreach (oo.w[i]) seen[int'(oo.w[i])] = 1;
      `checkd(seen.size(), 2048);
    end
    // Nor those of a dist of an expression of their elements, which keeps its weights
    repeat (50) begin
      automatic bit seen[int];
      randomize_result = eo.randomize();
      `checkd(randomize_result, 1);
      foreach (eo.w[i]) seen[int'(eo.w[i])] = 1;
      `checkd(seen.size(), 33);
      if ((eo.w[0] ^ eo.w[1]) < 4) ++nex;
    end
    // 9 in 10 of 50 below 4, within 5 sigma
    `checkd(nex >= 35, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
