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

// A random variable wider than 64 bits held below a bound of 64 bits or fewer takes the values
// a 64-bit one takes, as a register field does, also seed for seed; under other constraints,
// or a wider bound, any value they allow

typedef bit [2046:0] wide_t;
typedef bit [64:0] mid_t;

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
  rand bit [63:0] value;
  int unsigned m_size;
  constraint valid_c {
    if (64 > m_size) {
      value < (64'(1) << m_size);
    }
  }
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

// Constraints solved as before
class Others;
  rand mid_t rel;
  rand mid_t other;
  rand mid_t sft;
  rand mid_t dst;
  rand mid_t sel;
  rand mid_t low;
  rand mid_t incl;
  rand bit [7:0] y;
  constraint rel_c {rel < other;}
  constraint sft_c {soft sft < 16;}
  constraint dst_c {
    dst dist {
      [0 : 15] := 1
    };
  }
  constraint sel_c {
    sel[7:0] < 8'd5;
    sel < 65'd1000;
  }
  constraint low_c {low > 65'd5;}
  constraint incl_c {
    incl <= 65'd40;
    incl >= 65'd30;
  }
endclass

typedef enum bit [99:0] {
  E0 = 0,
  E1 = 1,
  E2 = 5
} wide_e;

// Wide enum variables are not sampled, so neither is a signed one solved with them
class Refused;
  rand bit signed [99:0] s;
  rand wide_e e;
  constraint s_c {
    s < 100'sd50;
    s > -100'sd50;
  }
  constraint e_c {e < E2;}
endclass

// Held within an interval of both bounds in one constraint
class Window;
  rand wide_t value;
  constraint window_c {value inside {[wide_t'(30) : wide_t'(40)]};}
endclass

class Ordered;
  rand mid_t v;
  rand bit [7:0] y;
  constraint c {
    v < 65'd100;
    y < 8'd3;
    solve y before v;
  }
endclass

module t;
  // Test: an interval within the low 64 bits, both its ends, the others zero after values of
  // them
  initial begin
    Window w;
    Field f;
    int randomize_result;
    bit seen_lo, seen_hi;
    w = new;
    w.srandom(1);
    repeat (100) begin
      randomize_result = w.randomize();
      `checkd(randomize_result, 1);
      `checkd(w.value >= 30 && w.value <= 40, 1);
      seen_lo |= w.value == 30;
      seen_hi |= w.value == 40;
    end
    `checkd(seen_lo && seen_hi, 1);
    f = new(29);
    f.value = '1;
    randomize_result = f.randomize();
    `checkd(randomize_result, 1);
    `checkd(f.value < (wide_t'(1) << 29), 1);
  end

  // Test: the same values as a 64-bit variable, seed for seed
  initial begin
    Field f;
    Narrow n;
    int randomize_result;
    f = new(29);
    n = new(29);
    f.srandom(5);
    n.srandom(5);
    repeat (20) begin
      randomize_result = f.randomize();
      `checkd(randomize_result, 1);
      randomize_result = n.randomize();
      `checkd(randomize_result, 1);
      `checkh(f.value, wide_t'(n.value));
    end
  end

  // Test: past 64 bits, any value the bound allows
  initial begin
    Field f;
    int randomize_result;
    bit past;
    f = new(100);
    repeat (20) begin
      randomize_result = f.randomize();
      `checkd(randomize_result, 1);
      `checkd(f.value < (wide_t'(1) << 100), 1);
      past |= f.value >= (wide_t'(1) << 64);
    end
    `checkd(past, 1);
    // A bound of 2^65 is also past them
    f.m_size = 65;
    past = 0;
    repeat (20) begin
      randomize_result = f.randomize();
      `checkd(randomize_result, 1);
      `checkd(f.value < (wide_t'(1) << 65), 1);
      past |= f.value >= (wide_t'(1) << 64);
    end
    `checkd(past, 1);
    // A bound of one value
    f.m_size = 0;
    randomize_result = f.randomize();
    `checkd(randomize_result, 1);
    `checkh(f.value, wide_t'(0));
  end

  // Test: the bound off, any value; rand_mode off, the value kept
  initial begin
    Field f;
    int randomize_result;
    bit past;
    f = new(4);
    f.valid_c.constraint_mode(0);
    repeat (20) begin
      randomize_result = f.randomize();
      `checkd(randomize_result, 1);
      past |= f.value >= (wide_t'(1) << 64);
    end
    `checkd(past, 1);
    f.valid_c.constraint_mode(1);
    f.value = 3;
    f.value.rand_mode(0);
    randomize_result = f.randomize();
    `checkd(randomize_result, 1);
    `checkh(f.value, wide_t'(3));
    f.value = 20;
    randomize_result = f.randomize();
    `checkd(randomize_result, 0);
  end

  // Test: other constraints
  initial begin
    Others o;
    Ordered d;
    int randomize_result;
    bit past;
    o = new;
    repeat (20) begin
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      `checkd(o.rel < o.other, 1);
      `checkd(o.sft < 16, 1);
      `checkd(o.dst < 16, 1);
      `checkd(o.sel[7:0] < 5 && o.sel < 1000, 1);
      `checkd(o.low > 5, 1);
      `checkd(o.incl >= 30 && o.incl <= 40, 1);
      past |= o.low >= (mid_t'(1) << 64);
    end
    `checkd(past, 1);
    d = new;
    repeat (5) begin
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      `checkd(d.v < 100 && d.y < 3, 1);
    end
    begin
      Refused f;
      bit negative;
      f = new;
      repeat (20) begin
        randomize_result = f.randomize();
        `checkd(randomize_result, 1);
        `checkd(f.s < 50 && f.s > -50, 1);
        `checkd(f.e != E2, 1);
        negative |= f.s < 0;
      end
      `checkd(negative, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
