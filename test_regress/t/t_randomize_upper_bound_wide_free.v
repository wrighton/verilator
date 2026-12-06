// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The fields of a register model, wider than 64 bits, held below a bound of at most 2^64, and
// those of rand_mode off within their bounds, randomize without the solver: the values of
// such a field of any width, seed for seed, or the values they keep

typedef bit [2046:0] wide_t;

class Field;
  rand wide_t value;
  int unsigned m_size;
  constraint valid_c {
    if (2047 > m_size) {
      value < (wide_t'(1) << m_size);
    }
  }
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class Narrow;
  rand bit [64:0] value;
  int unsigned m_size;
  constraint valid_c {value < (65'(1) << m_size);}
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

// Of rand_mode off, a 64-bit variable whose bound leaves it all 64-bit values, which are not
// sampled, beside one sampled
class Kept;
  rand bit [63:0] q;
  rand bit [7:0] r;
  bit [63:0] lim;
  constraint q_c {q <= lim;}
  constraint r_c {r < 8'd10;}
endclass

// Of rand_mode off, variables of 8, 16 and 32 bits, whose values hold their constraints, beside
// one sampled
class KeptNarrow;
  rand bit [7:0] b8;
  rand bit [15:0] b16;
  rand bit [31:0] b32;
  rand bit [7:0] r;
  constraint b8_c {b8 < 8'd100;}
  constraint b16_c {b16 < 16'd1000;}
  constraint b32_c {b32 < 32'd100000;}
  constraint r_c {r < 8'd10;}
endclass

class Reg;
  rand Field f[4];
  function new();
    f[0] = new(64);
    f[1] = new(64);
    f[2] = new(8);
    f[3] = new(1);
    // Not random, as a field of a read-only access policy
    f[1].value = wide_t'(64'hfedc_ba98_7654_3210);
    f[1].value.rand_mode(0);
    f[3].value = 1;
    f[3].value.rand_mode(0);
  endfunction
endclass

class Block;
  rand Reg r[];
  function new(int n);
    r = new[n];
    foreach (r[i]) r[i] = new;
  endfunction
endclass

class Cfg;
  rand Block b;
  function new(int n);
    b = new(n);
  endfunction
endclass

module t;
  initial begin
    Field f;
    Narrow n;
    Cfg c;
    Kept k;
    KeptNarrow kn;
    int randomize_result;
    bit top;
    // Test: a bound of 2^64, the values of a field of 65 bits, seed for seed
    f = new(64);
    n = new(64);
    f.srandom(3);
    n.srandom(3);
    repeat (20) begin
      randomize_result = f.randomize();
      `checkd(randomize_result, 1);
      randomize_result = n.randomize();
      `checkd(randomize_result, 1);
      `checkh(f.value, wide_t'(n.value));
      top |= f.value[63];
    end
    `checkd(top, 1);
    // Test: a variable of rand_mode off with all 64-bit values, kept, beside one sampled
    k = new;
    k.lim = '1;
    k.q = 64'h0123_4567_89ab_cdef;
    k.q.rand_mode(0);
    repeat (5) begin
      randomize_result = k.randomize();
      `checkd(randomize_result, 1);
      `checkh(k.q, 64'h0123_4567_89ab_cdef);
      `checkd(k.r < 8'd10, 1);
    end
    // Test: variables of rand_mode off of 8, 16 and 32 bits, kept, beside one sampled
    kn = new;
    kn.b8 = 8'd7;
    kn.b16 = 16'd300;
    kn.b32 = 32'd70000;
    kn.b8.rand_mode(0);
    kn.b16.rand_mode(0);
    kn.b32.rand_mode(0);
    repeat (5) begin
      randomize_result = kn.randomize();
      `checkd(randomize_result, 1);
      `checkd(kn.b8, 8'd7);
      `checkd(kn.b16, 16'd300);
      `checkd(kn.b32, 32'd70000);
      `checkd(kn.r < 8'd10, 1);
    end
    // Test: rand_mode off, within the bound, the value kept
    f = new(8);
    f.value = 5;
    f.value.rand_mode(0);
    randomize_result = f.randomize();
    `checkd(randomize_result, 1);
    `checkh(f.value, wide_t'(5));
    // Test: a register model of such fields
    c = new(256);
    repeat (2) begin
      randomize_result = c.randomize();
      `checkd(randomize_result, 1);
      foreach (c.b.r[i]) begin
        `checkd(c.b.r[i].f[0].value < (wide_t'(1) << 64), 1);
        `checkh(c.b.r[i].f[1].value, wide_t'(64'hfedc_ba98_7654_3210));
        `checkd(c.b.r[i].f[2].value < 256, 1);
        `checkh(c.b.r[i].f[3].value, wide_t'(1));
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
