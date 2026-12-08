// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The logic of solves phase by phase (solve...before): QF_ABV, unprobed for a solve of few
// constraints or of an operation bit-blasting solves slowly, as these. A solve of many
// constraints otherwise is probed, and takes QF_BV if z3's SMT core finds its first check
// hard: see t_randomize_uniform_phased.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Small;
  rand bit [2:0] small_a, small_b;
  constraint c {
    small_a + small_b < 6;
    solve small_a before small_b;
  }
endclass

class SmallSoft;
  rand bit [2:0] soft_a, soft_b;
  constraint c {
    soft_a + soft_b < 6;
    soft soft_a == 2;
    soft soft_b == 3;
    soft_a != 2;
    solve soft_a before soft_b;
  }
endclass

class Ordered;
  rand bit [3:0] ord_x, ord_y, ord_z;
  constraint c {
    ord_x < ord_y;
    ord_y < ord_z;
    solve ord_x before ord_y;
    solve ord_y before ord_z;
  }
endclass

class Summed;
  rand bit [15:0] sum_p, sum_q;
  rand bit [15:0] sum_r[24];
  constraint c {
    sum_p < 100;
    sum_q > sum_p;
    foreach (sum_r[i]) sum_r[i] < sum_q;
    sum_r.sum() with (32'(item)) < 32'd100000;
    solve sum_p before sum_q;
  }
endclass

// A shift by a variable amount, which bit-blasting solves many times slower, keeps QF_ABV
class Shifted;
  rand bit [63:0] shift_a, shift_b, shift_c;
  constraint c {
    shift_a != 0;
    shift_c == shift_a >> shift_b;
    solve shift_b before shift_a;
  }
endclass

// Products, quotients and shifts by literals, each solve phased: QF_ABV, as these are few
// constraints; a quotient or remainder other than an unsigned one by a power of two, or a
// product wider than 64 bits, is an operation bit-blasting solves slowly
class LitProduct;
  rand bit [7:0] lp_a, lp_b, lp_c;
  constraint c {
    lp_b == lp_a * 8'd3;
    lp_c == (lp_a + lp_b) * 8'd5;
    solve lp_a before lp_b;
  }
endclass

class LitBinary;
  rand bit [6:0] lb_a, lb_b, lb_c;
  constraint c {
    lb_b == 7'd3 * lb_a;
    lb_c == lb_a % 7'd16;
    solve lb_a before lb_b;
  }
endclass

// The constraints are classified in order, up to the first costly one
class LitQuotient;
  rand bit [7:0] lq_a, lq_b, lq_c, lq_d, lq_e;
  constraint c {
    lq_b == lq_a / 8'd16;
    lq_c == lq_a % 8'd16;
    lq_e == lq_a / 8'hAA;
    lq_d == lq_a / 8'd3;
    solve lq_a before lq_b;
  }
endclass

class LitSigned;
  rand bit signed [7:0] ls_a, ls_b;
  constraint c {
    ls_b == ls_a / 8'sd4;
    solve ls_a before ls_b;
  }
endclass

class LitWide;
  rand bit [127:0] lw_a, lw_b, lw_c, lw_d;
  bit [127:0] factor = 128'd3;
  constraint c {
    lw_d == lw_a >> 128'h1_0000_0000_0000_0002;
    lw_b == lw_a << 128'd2;
    lw_c == lw_a * factor;
    solve lw_a before lw_b;
  }
endclass

class LitWideProduct;
  rand bit [127:0] lx_a, lx_b;
  bit [127:0] factor = 128'd3;
  constraint c {
    lx_b == lx_a * factor;
    solve lx_a before lx_b;
  }
endclass

// Many constraints with a product by a literal: probed once; with a quotient by 3, not
class PaddedProduct;
  rand bit [7:0] pp_a, pp_b;
  bit [9:0] pad[1000];
  constraint c {
    pp_b == pp_a * 8'd3;
    solve pp_a before pp_b;
    foreach (pad[i]) 10'(pp_a) != pad[i];
  }
  function new;
    foreach (pad[i]) pad[i] = 10'(i + 256);
  endfunction
endclass

class PaddedQuotient;
  rand bit [7:0] pq_a, pq_b;
  bit [9:0] pad[1000];
  constraint c {
    pq_b == pq_a / 8'd3;
    solve pq_a before pq_b;
    foreach (pad[i]) 10'(pq_a) != pad[i];
  }
  function new;
    foreach (pad[i]) pad[i] = 10'(i + 256);
  endfunction
endclass

module t;
  initial begin
    int ok;
    LitProduct lp;
    LitBinary lb;
    LitQuotient lq;
    LitSigned ls;
    LitWide lw;
    LitWideProduct lx;
    PaddedProduct pp;
    PaddedQuotient pq;
    lp = new;
    lb = new;
    lq = new;
    ls = new;
    lw = new;
    lx = new;
    pp = new;
    pq = new;
    repeat (8) begin
      ok = lp.randomize();
      `checkd(ok, 1);
      `checkd(lp.lp_b, lp.lp_a * 8'd3);
      `checkd(lp.lp_c, (lp.lp_a + lp.lp_b) * 8'd5);
      ok = lb.randomize();
      `checkd(ok, 1);
      `checkd(lb.lb_b, 7'd3 * lb.lb_a);
      `checkd(lb.lb_c, lb.lb_a % 7'd16);
      ok = lq.randomize();
      `checkd(ok, 1);
      `checkd(lq.lq_b, lq.lq_a / 8'd16);
      `checkd(lq.lq_c, lq.lq_a % 8'd16);
      `checkd(lq.lq_d, lq.lq_a / 8'd3);
      `checkd(lq.lq_e, lq.lq_a / 8'hAA);
      ok = ls.randomize();
      `checkd(ok, 1);
      `checkd(ls.ls_b, ls.ls_a / 8'sd4);
      ok = lw.randomize();
      `checkd(ok, 1);
      `checkd(lw.lw_b, lw.lw_a << 2);
      `checkd(lw.lw_c, lw.lw_a * lw.factor);
      `checkd(lw.lw_d, 128'd0);
      ok = lx.randomize();
      `checkd(ok, 1);
      `checkd(lx.lx_b, lx.lx_a * lx.factor);
      ok = pp.randomize();
      `checkd(ok, 1);
      `checkd(pp.pp_b, pp.pp_a * 8'd3);
      ok = pq.randomize();
      `checkd(ok, 1);
      `checkd(pq.pq_b, pq.pq_a / 8'd3);
    end
    repeat (8) begin
      // A new object each time
      automatic Small sm = new;
      automatic SmallSoft soft_obj = new;
      automatic Ordered ord = new;
      automatic Summed summed = new;
      automatic Shifted shifted = new;
      ok = sm.randomize();
      `checkd(ok, 1);
      if (sm.small_a + sm.small_b >= 6) `stop;
      ok = soft_obj.randomize();
      `checkd(ok, 1);
      `checkd(soft_obj.soft_b, 3);
      if (soft_obj.soft_a == 2 || soft_obj.soft_a + soft_obj.soft_b >= 6) `stop;
      ok = ord.randomize();
      `checkd(ok, 1);
      if (!(ord.ord_x < ord.ord_y && ord.ord_y < ord.ord_z)) `stop;
      ok = summed.randomize();
      `checkd(ok, 1);
      if (summed.sum_p >= 100 || summed.sum_q <= summed.sum_p) `stop;
      foreach (summed.sum_r[i]) if (summed.sum_r[i] >= summed.sum_q) `stop;
      ok = shifted.randomize();
      `checkd(ok, 1);
      `checkd(shifted.shift_c, shifted.shift_a >> shifted.shift_b);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
