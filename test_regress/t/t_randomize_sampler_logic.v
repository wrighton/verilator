// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Objects seeded alike draw the same values, whichever object of their class is randomized
// first and whatever the solver does for the first one: a sum of many wide terms, whose solutions
// the sampler finds with another logic than for the others, also when an object of the class
// with an easy bound comes first.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Wide;
  rand bit [15:0] big_r[22];
  bit [31:0] bound = 360448;
  constraint c {big_r.sum() with (32'(item)) < bound;}
endclass

class Sum8;
  rand bit [15:0] small_r[8];
  constraint c {small_r.sum() with (32'(item)) < 32'd100000;}
endclass

class Bits;
  rand bit [63:0] bits_a, bits_b;
  constraint c {
    (bits_a & bits_b) == 0;
    bits_a[3:0] != 0;
  }
endclass

module t;
  // Three calls each, from seed 5: the sampler takes over from the second call on
  function automatic void draw_wide(Wide o, ref bit [15:0] got[3][22]);
    int ok;
    o.srandom(5);
    for (int k = 0; k < 3; ++k) begin
      ok = o.randomize();
      `checkd(ok, 1);
      if ((o.big_r.sum() with (32'(item))) >= o.bound) `stop;
      got[k] = o.big_r;
    end
  endfunction

  function automatic void draw_sum8(Sum8 o, ref bit [15:0] got[3][8]);
    int ok;
    o.srandom(5);
    for (int k = 0; k < 3; ++k) begin
      ok = o.randomize();
      `checkd(ok, 1);
      if ((o.small_r.sum() with (32'(item))) >= 100000) `stop;
      got[k] = o.small_r;
    end
  endfunction

  function automatic void draw_bits(Bits o, ref bit [63:0] got[3][2]);
    int ok;
    o.srandom(5);
    for (int k = 0; k < 3; ++k) begin
      ok = o.randomize();
      `checkd(ok, 1);
      if ((o.bits_a & o.bits_b) != 0 || o.bits_a[3:0] == 0) `stop;
      got[k][0] = o.bits_a;
      got[k][1] = o.bits_b;
    end
  endfunction

  initial begin
    // Each class: the first object of its constraints, then a second one seeded alike; of the
    // wide sum, an object with an easy bound is randomized before both
    begin
      automatic Wide easy = new;
      automatic Wide first = new;
      automatic Wide second = new;
      bit [15:0] a[3][22], b[3][22];
      easy.bound = 1;
      draw_wide(easy, a);
      foreach (a[k, i]) `checkd(a[k][i], 0);
      draw_wide(first, a);
      draw_wide(second, b);
      if (a != b) `stop;
    end
    begin
      automatic Sum8 first = new;
      automatic Sum8 second = new;
      bit [15:0] a[3][8], b[3][8];
      draw_sum8(first, a);
      draw_sum8(second, b);
      if (a != b) `stop;
    end
    begin
      automatic Bits first = new;
      automatic Bits second = new;
      bit [63:0] a[3][2], b[3][2];
      draw_bits(first, a);
      draw_bits(second, b);
      if (a != b) `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
