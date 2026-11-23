// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkrd(gotv,v,vw,pos,w) `checkh(65'(gotv), rd(65'(v), vw, pos, w))
// verilog_format: on

// verilator lint_off ASCRANGE
// verilator lint_off SELRANGE
// verilator lint_off WIDTH

// Bits [pos +: w] of the vw-bit value v, where a bit out of range reads zero
// (IEEE 1800-2023 11.5.1). Only positions in range are selected.
function automatic bit [64:0] rd(bit [64:0] v, int vw, longint pos, int w);
  rd = '0;
  for (longint k = 0; k < w; ++k) begin
    if (pos + k >= 0 && pos + k < vw) rd[k] = v[pos+k];
  end
endfunction

class Unique;
  rand bit [7:0] x;
  rand bit [2:0] i;
  constraint c {
    x == 8'b0000_0100;
    x[i] == 1'b1;
  }
endclass

class RandIndex;
  rand bit [7:0] a;
  rand bit [0:7] b;
  rand bit [15:8] c;
  rand bit [64:0] w;
  rand bit [3:0] i;
  rand bit [4:0] j;
  rand bit signed [3:0] s;
  rand bit [39:0] l;
  rand bit [69:0] h;
  rand bit [6:0] k;
  rand bit ab, bb, cb, sb, lb, hb, wb;
  rand bit [3:0] ap, am, bp, cm, sp;
  constraint c_sel {
    ab == a[i];
    bb == b[i];
    cb == c[j];
    sb == a[s];
    lb == a[l];
    hb == a[h];
    wb == w[k];
    ap == a[i+:4];
    am == a[i-:4];
    bp == b[i+:4];
    cm == c[j-:4];
    sp == a[s+:4];
  }
  constraint c_wide {
    l < 16 || l[39:32] == 8'h01;
    h < 16 || h[69];
  }
endclass

class StateIndex;
  rand bit [7:0] x;
  rand bit [0:7] b;
  int i;
  rand bit y;
  rand bit [3:0] yp, ym, bp;
  constraint c {
    x == 8'hff;
    b == 8'hff;
    y == x[i];
    yp == x[i+:4];
    ym == x[i-:4];
    bp == b[i+:4];
  }
endclass

// Part-selects of values wider than an int from positions known when randomize() is called:
// in range, partly above or below the value, whose bits there read zero, and outside it
class StateIndexWide;
  rand bit [63:0] x;
  rand bit [99:0] y;
  int k;
  int m;
  bit [7:0] vx;
  bit [11:0] vy;
  constraint c {
    x[k+:8] == vx;
    y[m+:12] == vy;
  }
endclass

// A part-select from a position given by a function with side effects, called once
class StateIndexCall;
  rand bit [99:0] x;
  int calls;
  function int nexti();
    ++calls;
    return calls % 90;
  endfunction
  constraint c {x[nexti()+:8] == 8'hc3;}
endclass

class ConstIndex;
  rand bit [7:0] x;
  rand bit [5:0] x6;
  rand bit y, y6, yw;
  rand bit [3:0] yp, yq, yn, ym, y64;
  constraint c {
    x == 8'hff;
    x6 == 6'h3f;
    yw == x[40'h1_0000_0002];
    y6 == x6[6];
    y64 == x6[7:4];
    y == x[20];
    yp == x[6+:4];
    yq == x[10+:4];
    yn == x[-2+:4];
    ym == x[-1-:4];
  }
endclass

class CondIndex;
  rand bit [7:0] x;
  int i;
  rand bit y;
  constraint c {
    x == 8'hff;
    if (x[i]) y == 1'b1;
    else y == 1'b0;
  }
endclass

class Solved;
  rand bit [7:0] x;
  int i;
  constraint c {x[i+:4] == 4'b0011;}
endclass

class Over;
  rand bit [7:0] x;
  rand bit [3:0] i;
  rand bit y;
  constraint c {
    i >= 8;
    y == x[i];
    y == 1'b1;
  }
endclass

class Unsat;
  rand bit [7:0] x;
  rand int i;
  constraint c {
    x == 8'hff;
    i == 6;
    x[i+:4] == 4'b1111;
  }
endclass

class Plain;
  rand bit [7:0] x;
  rand bit y;
endclass

class Modes;
  rand bit [7:0] x;
  rand int i;
  rand bit y;
  constraint c {y == x[i];}
endclass

module t;
  int randomize_result;

  initial begin
    // Test: the only position that satisfies the constraint is found
    begin
      automatic Unique o = new;
      repeat (8) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkh(o.i, 3'd2);
      end
    end

    // Test: random positions, in and out of range, read as the select does
    begin
      automatic RandIndex o = new;
      automatic int outOfRange = 0;
      repeat (40) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        if (o.i > 7) ++outOfRange;
        `checkrd(o.ab, o.a, 8, o.i, 1);
        `checkrd(o.bb, o.b, 8, 7 - longint'(o.i), 1);
        `checkrd(o.cb, o.c, 8, longint'(o.j) - 8, 1);
        `checkrd(o.sb, o.a, 8, o.s, 1);
        `checkrd(o.lb, o.a, 8, o.l, 1);
        `checkh(o.hb, o.h < 8 ? o.a[o.h[2:0]] : 1'b0);
        `checkrd(o.wb, o.w, 65, o.k, 1);
        `checkrd(o.ap, o.a, 8, o.i, 4);
        `checkrd(o.am, o.a, 8, longint'(o.i) - 3, 4);
        // b[i+:4] is b[i:i+3], so its least significant bit is b[i+3]
        `checkrd(o.bp, o.b, 8, 4 - longint'(o.i), 4);
        `checkrd(o.cm, o.c, 8, longint'(o.j) - 11, 4);
        `checkrd(o.sp, o.a, 8, o.s, 4);
      end
      if (outOfRange == 0 || outOfRange == 40) `stop;
    end

    // Test: state positions, including negative ones, read zero out of range
    begin
      automatic StateIndex o = new;
      automatic int positions[$] = '{-12, -5, -2, -1, 0, 1, 3, 6, 7, 8, 10, 11, 20, 32'h7fffffff};
      foreach (positions[n]) begin
        o.i = positions[n];
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkrd(o.y, o.x, 8, o.i, 1);
        `checkrd(o.yp, o.x, 8, o.i, 4);
        `checkrd(o.ym, o.x, 8, longint'(o.i) - 3, 4);
        `checkrd(o.bp, o.b, 8, 4 - longint'(o.i), 4);
      end
    end

    // Test: constant positions out of range
    begin
      automatic ConstIndex o = new;
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkh(o.yw, 1'b0);
      `checkh(o.y6, 1'b0);
      `checkh(o.y64, 4'b0011);
      `checkh(o.y, 1'b0);
      `checkh(o.yp, 4'b0011);
      `checkh(o.yq, 4'b0000);
      `checkh(o.yn, 4'b1100);
      `checkh(o.ym, 4'b0000);
    end

    // Test: a condition reads zero out of range
    begin
      automatic CondIndex o = new;
      o.i = 19;
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkh(o.y, 1'b0);
      o.i = 3;
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkh(o.y, 1'b1);
    end

    // Test: the selected value is solved, and bits out of range stay zero
    begin
      automatic Solved o = new;
      o.i = 6;
      repeat (4) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkh(o.x[7:6], 2'b11);
      end
      o.i = 10;
      randomize_result = o.randomize();
      `checkd(randomize_result, 0);
    end

    // Test: over-constrained and unsatisfiable selects fail
    begin
      automatic Over over = new;
      automatic Unsat unsat = new;
      automatic Plain plain = new;
      randomize_result = over.randomize();
      `checkd(randomize_result, 0);
      randomize_result = unsat.randomize();
      `checkd(randomize_result, 0);
      // An unrelated randomization still succeeds afterwards
      randomize_result = plain.randomize() with {x == 8'h5a;};
      `checkd(randomize_result, 1);
      `checkh(plain.x, 8'h5a);
    end

    // Test: inline constraints read zero out of range
    begin
      automatic Plain o = new;
      automatic int i = 20;
      automatic bit [7:0] lx;
      automatic bit ly;
      randomize_result = o.randomize() with {x == 8'hff; y == x[i];};
      `checkd(randomize_result, 1);
      `checkh(o.y, 1'b0);
      randomize_result = std::randomize(lx, ly) with {lx == 8'hff; ly == lx[i];};
      `checkd(randomize_result, 1);
      `checkh(ly, 1'b0);
    end

    // Test: a select of state only reads zero out of range
    begin
      automatic Modes o = new;
      o.x = 8'hff;
      o.i = 20;
      o.x.rand_mode(0);
      o.i.rand_mode(0);
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkh(o.y, 1'b0);
      randomize_result = o.randomize(null);
      `checkd(randomize_result, 1);
      o.y = 1'b1;
      randomize_result = o.randomize(null);
      `checkd(randomize_result, 0);
    end

    begin
      automatic StateIndexCall o = new;
      for (int i = 1; i <= 3; ++i) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(o.calls, i);
        `checkh(o.x[i+:8], 8'hc3);
      end
    end

    begin
      automatic StateIndexWide o = new;
      o.k = 8;
      o.m = 40;
      o.vx = 8'h0f;
      o.vy = 12'h3c5;
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkh(o.x[15:8], 8'h0f);
      `checkh(o.y[51:40], 12'h3c5);
      o.k = 60;
      o.m = 94;
      o.vy = 12'h03f;
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkh(o.x[63:60], 4'hf);
      `checkh(o.y[99:94], 6'h3f);
      o.m = 95;
      randomize_result = o.randomize();
      `checkd(randomize_result, 0);
      o.k = -4;
      o.m = -2;
      o.vx = 8'hf0;
      o.vy = 12'hff0;
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkh(o.x[3:0], 4'hf);
      `checkh(o.y[9:0], 10'h3fc);
      o.k = 64;
      o.m = 100;
      o.vx = 8'h00;
      o.vy = 12'h000;
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      o.vx = 8'h01;
      randomize_result = o.randomize();
      `checkd(randomize_result, 0);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// verilator lint_on WIDTH
// verilator lint_on SELRANGE
// verilator lint_on ASCRANGE
