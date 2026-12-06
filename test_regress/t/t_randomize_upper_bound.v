// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A random variable a hard constraint holds below a bound read from state takes only the values
// below it, whatever bounds, guards, constraint_mode() and rand_mode() leave it

typedef bit [1022:0] wide_t;

// As a field of a register: its value below 2^size
class Field;
  rand wide_t value;
  int unsigned m_size;
  constraint valid_c {if (1023 > m_size) {value < (wide_t'(1) << m_size);}}
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class Reg;
  rand Field f;
  rand Field g;
  int unsigned want;
  constraint c {
    f.value == wide_t'(want);
    g.value > f.value;
  }
  function new();
    f = new(4);
    g = new(8);
  endfunction
endclass

class Bounds;
  rand bit [64:0] x;
  rand bit [64:0] y;
  rand bit [6:0] z;
  rand bit [6:0] w;
  rand bit r;
  rand int s;
  bit [64:0] lo_lim;
  bit [64:0] hi_lim;
  bit [64:0] y_lim;
  bit [6:0] z_lim;
  bit [6:0] w_lim;
  bit en;
  int s_lim;
  rand bit [64:0] u;
  bit [64:0] lims[2];
  int lq[$];
  constraint two_c {x < hi_lim && lo_lim > x;}
  constraint incl_c {y <= y_lim;}
  constraint wide_c {z_lim >= z;}
  constraint guard_c {
    if (en) {w_lim > 0 -> w < w_lim;}
    w > 7'd20;
  }
  constraint rand_guard_c {
    if (r) y < 65'd10;
    y > 65'd100 || r;
  }
  constraint signed_c {
    s < s_lim;
    s > -5;
  }
  constraint sel_c {
    u < lims[1];
    u <= 65'(lq.size());
  }
  constraint loop_c {if (en) {foreach (lims[i]) z < 7'd100;}}
endclass

module t;
  // Test: register fields, bounded through member objects
  initial begin
    Reg rg;
    int randomize_result;
    rg = new;
    rg.want = 9;
    randomize_result = rg.randomize();
    `checkd(randomize_result, 1);
    `checkh(rg.f.value, wide_t'(9));
    `checkd(rg.g.value > rg.f.value, 1);
    `checkd(rg.g.value < wide_t'(256), 1);
    // Beyond the bound
    rg.want = 20;
    randomize_result = rg.randomize();
    `checkd(randomize_result, 0);
    // A bound of the state at each call
    rg.f.m_size = 6;
    randomize_result = rg.randomize();
    `checkd(randomize_result, 1);
    `checkh(rg.f.value, wide_t'(20));
    // rand_mode off, the value beyond the bound
    rg.f.m_size = 4;
    rg.f.value.rand_mode(0);
    randomize_result = rg.randomize();
    `checkd(randomize_result, 0);
    rg.f.value.rand_mode(1);
    // The whole width
    rg.f.m_size = 1023;
    rg.g.m_size = 1023;
    rg.want = 32'hffffffff;
    randomize_result = rg.randomize();
    `checkd(randomize_result, 1);
    `checkh(rg.f.value, wide_t'(32'hffffffff));
  end

  // Test: std::randomize() of a variable
  initial begin
    bit [98:0] v;
    int randomize_result;
    repeat (10) begin
      randomize_result = std::randomize(v) with {v < 99'd5;};
      `checkd(randomize_result, 1);
      `checkd(v < 99'd5, 1);
    end
  end

  // Test: several bounds, inclusive, reversed, wider than the variable, guarded, signed
  initial begin
    Bounds b;
    int randomize_result;
    bit past;
    b = new;
    b.hi_lim = 65'h1_0000_0000_0000_0000;
    b.y_lim = 65'h1_ffff_ffff_ffff_ffff;
    b.lo_lim = 65'd3;
    b.z_lim = 7'd127;
    b.w_lim = 7'd30;
    b.en = 1;
    b.s_lim = 5;
    b.lims[1] = 65'd50;
    b.lq = '{1, 2, 3, 4, 5, 6, 7};
    repeat (20) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.x < 65'd3, 1);
      `checkd(b.y <= b.y_lim, 1);
      `checkd(b.w > 7'd20 && b.w < 7'd30, 1);
      `checkd(b.r ? b.y < 65'd10 : b.y > 65'd100, 1);
      `checkd(b.s > -5 && b.s < 5, 1);
      `checkd(b.u <= 65'd7, 1);
    end
    // Inclusive of a bound of zero
    b.y_lim = 65'd0;
    randomize_result = b.randomize();
    `checkd(randomize_result, 1);
    `checkh(b.y, 65'd0);
    `checkd(b.r, 1);
    // A bound of zero holds none
    b.y_lim = 65'd500;
    b.lo_lim = 65'd0;
    randomize_result = b.randomize();
    `checkd(randomize_result, 0);
    b.lo_lim = 65'd3;
    // The bounds off, a value past them
    b.two_c.constraint_mode(0);
    past = 0;
    repeat (20) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      past |= b.x >= 65'd3;
    end
    `checkd(past, 1);
    b.two_c.constraint_mode(1);
    // Unguarded, a value past the bound
    b.en = 0;
    b.w_lim = 7'd1;
    repeat (20) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.w > 7'd20, 1);
    end
    b.en = 1;
    randomize_result = b.randomize();
    `checkd(randomize_result, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
