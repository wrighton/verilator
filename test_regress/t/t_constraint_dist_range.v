// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
`define check_tol(gotv,expv) `check_range((gotv), (expv)*(100-TOL_PCT)/100, (expv)*(100+TOL_PCT)/100)
// Count of nv draws of probability pnum/pden within 5 standard deviations: a correct draw fails
// with a probability below 1e-6
`define check_p(gotv,nv,pnum,pden) do begin real p_, m_, s_; p_ = real'(pnum) / real'(pden); m_ = real'(nv) * p_; s_ = 5.0 * $sqrt(m_ * (1.0 - p_)); if (real'(gotv) < m_ - s_ || real'(gotv) > m_ + s_) begin $write("%%Error: %s:%0d:  got=%0d exp=%0.1f+-%0.1f\n", `__FILE__,`__LINE__, (gotv), m_, s_); `stop; end end while(0);
// verilog_format: on

// Scalar: uniform over [0:9] (10% each)
class DistScalarRange;
  rand bit [3:0] x;
  constraint c {
    x dist {
      [4'd0 : 4'd9] := 1
    };
  }
endclass

// Array foreach: uniform over [0:4] (20% each per element)
class DistForeachUniform;
  rand bit [2:0] a[5];
  constraint c {
    foreach (a[i])
    a[i] dist {[3'd0 : 3'd4] := 1};
  }
endclass

// Array foreach: mixed single + range
//   a[i] dist {0 := 5, [1:9] := 1}  total weight = 5+9 = 14
//   0: 5/14 ~= 35.7%,  1..9: 1/14 ~= 7.1% each
class DistForeachMixed;
  rand bit [3:0] a[5];
  constraint c {
    foreach (a[i])
    a[i] dist {
      4'd0 := 5,
      [4'd1 : 4'd9] := 1
    };
  }
endclass

// Scalar signed int: uniform over negative range [-9:0] (10% each)
class DistNegRange;
  rand int x;
  constraint c {
    x dist {
      [-9 : 0] := 1
    };
  }
endclass

// Non-constant unsigned range bounds: uniform over [lo_val:hi_val] = [2:7] (6 values)
class DistVarRangeUnsigned;
  rand bit [3:0] x;
  bit [3:0] lo_val = 4'd2, hi_val = 4'd7;
  constraint c {
    x dist {
      [lo_val : hi_val] := 1
    };
  }
endclass

// Mixed const/non-const bounds: lo is constant, hi is a variable [1:hi_val] = [1:7]
class DistMixedBounds;
  rand bit [3:0] x;
  bit [3:0] hi_val = 4'd7;
  constraint c {
    x dist {
      [4'd1 : hi_val] := 1
    };
  }
endclass

// Unbounded '$' bounds are the min/max of the dist expression's type
class DistUnbounded;
  rand int a;
  rand bit [6:0] b;
  rand byte c;
  rand int d;
  constraint c_a {a dist {[100 : $] := 1};}
  constraint c_b {
    b dist {
      [$ : 5] :/ 1,
      [120 : $] :/ 3
    };
  }
  // 29 values in [-128:-100], 28 values in [100:127]
  constraint c_c {
    c dist {
      [$ : -100] := 1,
      [100 : $] := 1
    };
  }
  constraint c_d {d dist {[$ : $] :/ 1};}
endclass

// Signed range spanning zero, := weight scaled by 11 values
class DistSignedSpan;
  rand int x;
  rand int y;
  int lo = -5;
  int hi = 5;
  constraint c {
    x dist {
      [-5 : 5] := 1,
      100 := 1
    };
  }
  // Same with non-constant bounds
  constraint c_y {
    y dist {
      [lo : hi] := 1,
      100 := 1
    };
  }
endclass

// Ranges of all 2^64 values
class DistFull64;
  rand bit [63:0] x;
  rand longint sx;
  constraint c_x {x dist {[$ : $] :/ 1};}
  constraint c_sx {sx dist {[$ : $] := 1};}
endclass

// Signed expression wider than 64 bits, with bounds that fit in 64 bits, one negative
class DistSignedWide;
  rand bit signed [79:0] w;
  rand bit signed [79:0] v;
  constraint c_w {w dist {[80'sd3 : 80'sd10] := 1};}
  constraint c_v {v dist {[-80'sd5 : 80'sd2] :/ 1};}
endclass

// Bounds past 64 bits: 4 values weighing as much as 5 := 4, all 2^64 values from 2^64, and a
// reversed range, which holds no values
class DistWideBounds;
  rand bit [79:0] x;
  rand bit [79:0] y;
  rand bit [79:0] z;
  constraint c_x {
    x dist {
      [80'h1_0000_0000_0000_0000 : 80'h1_0000_0000_0000_0003] := 1,
      80'd5 := 4
    };
  }
  constraint c_y {y dist {[80'h1_0000_0000_0000_0000 : 80'h1_ffff_ffff_ffff_ffff] :/ 1};}
  constraint c_z {z dist {[80'd10 : 80'd3] :/ 1, 80'd20 := 1, 80'd30 := 3};}
endclass

// A single-range distribution used at both native and solver-backed widths.
class DistDrawOnce #(parameter int WIDTH = 32);
  rand bit [WIDTH-1:0] x;
  constraint c_x {x dist {[WIDTH'(3) : WIDTH'(10)] := 1};}
endclass

// Signed range crossing zero: -1, 0, 1 and 5 each 1/4
class DistCrossZero;
  rand int x;
  constraint c {
    x dist {
      [-1 : 1] := 1,
      5 := 1
    };
  }
endclass

// Literal 7-bit signed bounds crossing zero: -3..2 each 1/8, 50 is 1/4
class DistCrossZeroLiteral;
  rand bit signed [6:0] x;
  constraint c {
    x dist {
      [7'sh7d : 7'sd2] := 1,
      7'sd50 := 2
    };
  }
endclass

// Non-constant 33-bit signed bounds crossing zero: -2..1 and 5 each 1/5
class DistCrossZeroVar;
  rand bit signed [32:0] x;
  bit signed [32:0] lo_val = -2, hi_val = 1;
  constraint c {
    x dist {
      [lo_val : hi_val] := 1,
      5 := 1
    };
  }
endclass

// ':/' on literal signed bounds crossing zero: -2..2 each 1/10, 9 is 1/2
class DistCrossZeroDiv;
  rand int x;
  constraint c {
    x dist {
      [32'shffff_fffe : 32'sd2] :/ 5,
      9 := 5
    };
  }
endclass

// Full 64-bit signed range: every value equally likely, so half are negative
class DistFull64Signed;
  rand longint x;
  constraint c {
    x dist {
      [64'sh8000_0000_0000_0000 : 64'sh7fff_ffff_ffff_ffff] := 1
    };
  }
endclass

// Full 64-bit unsigned range by state-variable bounds with ':/': the range is 1/2, 5 is 1/2
class DistFull64Var;
  rand bit [63:0] x;
  bit [63:0] lo_val = 0, hi_val = '1;
  constraint c {
    x dist {
      [lo_val : hi_val] :/ 1,
      64'd5 := 1
    };
  }
endclass

// Empty ranges (low bound above high bound) are never drawn: 5 is 1/4, 7 is 3/4
class DistEmptyRange;
  rand int x;
  int lo_val = 1, hi_val = -1;
  constraint c {
    x dist {
      [1 : -1] := 1,
      [lo_val : hi_val] := 1,
      [3 : 1] :/ 4,
      [lo_val : hi_val] :/ 4,
      5 := 1,
      7 := 3
    };
  }
endclass

// Range bounds solved together with the dist: the range is 1/2, 100 is 1/2
class DistRandBounds;
  rand bit [6:0] x, y, z;
  constraint c_swap {y > z;}
  constraint c {
    y < z;
    z < 50;
    x dist {
      [y : z] :/ 1,
      7'd100 := 1
    };
  }
endclass

// Non-constant 64-bit bounds of all 2^64 values of a wider expression: the range is 1/2, 5 is 1/2
// verilator lint_off WIDTHEXPAND
class DistWideFull64Var;
  rand bit [64:0] x;
  bit [63:0] lo_val = 0, hi_val = '1;
  constraint c {
    x dist {
      [lo_val : hi_val] :/ 1,
      65'd5 := 1
    };
  }
endclass

// Likewise weighted by value: the range of 2^64 values is about 1/2, the other value 1/2
class DistWideFull64VarEach;
  rand bit [127:0] x;
  bit [63:0] lo_val = 0, hi_val = '1;
  constraint c {
    x dist {
      [lo_val : hi_val] := 1,
      128'h1_0000_0000_0000_0000_0000 := 64'hffff_ffff_ffff_ffff
    };
  }
endclass
// verilator lint_on WIDTHEXPAND

// All 2^64 values of constant bounds, of a count of 0 at 64 bits: the range is 1/2, 5 is 1/2
class DistConstFull64Pair;
  rand bit [63:0] x;
  constraint c {
    x dist {
      [64'h0 : 64'hffff_ffff_ffff_ffff] :/ 1,
      64'd5 := 1
    };
  }
endclass

// A range whose state bounds are reversed has no value, so is never drawn, also where its first
// bound is the value of another item: 5 is 1/2, the range 10..19 is 1/2
class DistEmptyRangeBound;
  rand int x;
  rand bit [3:0] y;
  int lo_val = 5, hi_val = 3;
  constraint c {
    x dist {
      [lo_val : hi_val] :/ 1000,
      5 :/ 1,
      [10 : 19] :/ 1
    };
  }
  constraint c_order {
    solve x before y;
    y == x[3:0];
  }
endclass

// A ':=' range with a bound solved with the dist weighs by the number of values it is solved
// with (IEEE 1800-2023 18.5.3). Each class alternates two sizes of the range between calls.

// Size 1 or 4: 100 is 1/2 or 1/5
class SolvedSpan;
  rand bit [6:0] x, y, z;
  int unsigned span;
  constraint c {
    y < 7'd50;
    z == y + 7'(span);
    x dist {
      [y : z] := 1,
      7'd100 := 1
    };
  }
endclass

// The range last, size 4 or 1: 100 is 1/2 or 4/5
class SolvedLast;
  rand bit [6:0] x, y;
  bit [6:0] lo;
  constraint c {
    y == lo;
    x dist {
      7'd100 := 4,
      [y : 7'd50] := 1
    };
  }
endclass

// Signed, the range between two values, size 16 or 2: the range is 4/5 or 1/3
class SolvedMiddle;
  rand int x, y;
  int lo;
  constraint c {
    y == lo;
    x dist {
      100 := 2,
      [y : 9] := 1,
      200 := 2
    };
  }
endclass

// The range of weight 0 or 1, size 4: 100 is 2/5 or 2/9
class SolvedWeightZero;
  rand bit [6:0] x, y;
  int unsigned wt;
  constraint c {
    y == 7'd10;
    x dist {
      7'd100 := 2,
      [y : 7'd13] := wt,
      7'd101 := 3
    };
  }
endclass

// Of 64 bits, to all ones, size 3 or 1: 5 is 1/4 or 1/2
class SolvedWide64;
  rand bit [63:0] x, y;
  bit [63:0] lo;
  constraint c {
    y == lo;
    x dist {
      [y : 64'hffff_ffff_ffff_ffff] := 1,
      64'd5 := 1
    };
  }
endclass

// Of none or 8 values of the expression: 14 is 1/4, or the range 2/3
// verilator lint_off WIDTHEXPAND
class SolvedNoValue;
  rand bit [3:0] x;
  rand int y;
  int lo;
  constraint c {
    y == lo;
    x dist {
      [y : y + 7] := 1,
      4'd14 := 1,
      4'd15 := 3
    };
  }
endclass

// Signed, of none or 4 values of the expression, of -8 to 7 (IEEE 1800-2023 11.4.13, 18.5.3):
// 5 is 1/4, or the range 1/2
class SolvedNoValueSigned;
  rand bit signed [3:0] x;
  rand int y;
  int lo;
  constraint c {
    y == lo;
    x dist {
      [y : y + 3] := 1,
      4'sd5 := 1,
      4'sd6 := 3
    };
  }
endclass
// verilator lint_on WIDTHEXPAND

// Bounds solved jointly with the dist, so weighted only approximately: constraints hold
class SolvedFree;
  rand bit [7:0] x, y, z;
  constraint c {
    y < 8'd16;
    z < 8'd16;
    x dist {
      [y : z] := 1,
      8'd100 := 4
    };
  }
endclass

// The only item, or with one of no weight
class SolvedOnly;
  rand bit [6:0] x, y, z;
  constraint c {
    y < 7'd50;
    z == y + 7'd3;
    x dist {[y : z] := 1};
  }
endclass
class SolvedOnlyZero;
  rand bit [6:0] x, y, z;
  constraint c {
    y < 7'd50;
    z == y + 7'd3;
    x dist {
      [y : z] := 1,
      7'd100 := 0
    };
  }
endclass

// '$' upper bound on a part-select is the highest value of the 20-bit slice
//   x[63:44] dist {0 :/ 1, [1:$] :/ 1}  ->  0: 50%,  1..2**20-1: 50%
class DistUnboundedSlice;
  rand bit [63:0] x;
  constraint c {
    x[63:44] dist {
      0 :/ 1,
      [1 : $] :/ 1
    };
  }
endclass

typedef bit signed [14:0] s15_t;

// '$' bounds of a signed type are its lowest and highest values
//   x dist {[$:-1] :/ 1, [0:$] :/ 1}  ->  -2**14..-1: 50%,  0..2**14-1: 50%
class DistUnboundedSigned;
  rand s15_t x;
  constraint c {
    x dist {
      [$ : -1] :/ 1,
      [0 : $] :/ 1
    };
  }
endclass

// ':=' on '$'-bounded ranges weights each of the 128 values equally
class DistUnboundedEach;
  rand bit [6:0] x;
  constraint c {
    x dist {
      [$ : 31] := 1,
      [32 : $] := 1
    };
  }
endclass

module t;
  parameter int N = 2000;  // randomize() calls per test
  parameter int TOL_PCT = 30;  // +-% tolerance on expected counts
  localparam int NS = 600;  // randomize() calls of each size of a solved range

  initial begin
    int randomize_result;

    // --- T1: scalar uniform [0:9] ---
    // 10 values, expected N/10 each
    begin
      automatic DistScalarRange obj = new();
      int cnt[10];
      foreach (cnt[v]) cnt[v] = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x > 4'd9) begin
          $write("%%Error: x=%0d outside valid range [0:9]\n", obj.x);
          `stop;
        end
        cnt[obj.x]++;
      end
      foreach (cnt[v]) `check_tol(cnt[v], N / 10)
    end

    // --- T2: array foreach uniform [0:4], 5 elements * N calls ---
    // total element samples = N*5; 5 values -> expected N each
    begin
      automatic DistForeachUniform obj = new();
      int cnt[5];
      foreach (cnt[v]) cnt[v] = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        foreach (obj.a[i]) begin
          if (obj.a[i] > 3'd4) begin
            $write("%%Error: a[%0d]=%0d outside valid range [0:4]\n", i, obj.a[i]);
            `stop;
          end
          cnt[obj.a[i]]++;
        end
      end
      foreach (cnt[v]) `check_tol(cnt[v], N)
    end

    // --- T3: array foreach mixed {0:=5, [1:9]:=1}, 5 elements * N calls ---
    // total element samples = N*5; total weight = 5+9 = 14
    // v=0:    expected N*5*5/14
    // v=1..9: expected N*5*1/14
    begin
      automatic DistForeachMixed obj = new();
      int cnt[10];
      foreach (cnt[v]) cnt[v] = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        foreach (obj.a[i]) begin
          if (obj.a[i] > 4'd9) begin
            $write("%%Error: a[%0d]=%0d outside valid range [0:9]\n", i, obj.a[i]);
            `stop;
          end
          cnt[obj.a[i]]++;
        end
      end
      `check_tol(cnt[0], N * 5 * 5 / 14)
      for (int v = 1; v <= 9; v++) `check_tol(cnt[v], N * 5 * 1 / 14)
    end

    // --- T4: signed int, uniform over negative range [-9:0] ---
    // 10 values, expected N/10 each
    // cnt[v] = count of (x == v-9), so v=0 -> x=-9, v=9 -> x=0
    begin
      automatic DistNegRange obj = new();
      int cnt[10];
      foreach (cnt[v]) cnt[v] = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x < -9 || obj.x > 0) begin
          $write("%%Error: x=%0d outside valid range [-9:0]\n", obj.x);
          `stop;
        end
        cnt[obj.x+9]++;
      end
      foreach (cnt[v]) `check_tol(cnt[v], N / 10)
    end

    // --- T5: non-constant unsigned range bounds [lo_val:hi_val] = [2:7] ---
    // 6 values, expected N/6 each
    begin
      automatic DistVarRangeUnsigned obj = new();
      int cnt[16];
      foreach (cnt[v]) cnt[v] = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x < 4'd2 || obj.x > 4'd7) begin
          $write("%%Error: x=%0d outside valid range [2:7]\n", obj.x);
          `stop;
        end
        cnt[obj.x]++;
      end
      for (int v = 2; v <= 7; v++) `check_tol(cnt[v], N / 6)
    end

    // --- T6: mixed const/non-const bounds [4'd1:hi_val] = [1:7] ---
    // 7 values, expected N/7 each
    begin
      automatic DistMixedBounds obj = new();
      int cnt[16];
      foreach (cnt[v]) cnt[v] = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x < 4'd1 || obj.x > 4'd7) begin
          $write("%%Error: x=%0d outside valid range [1:7]\n", obj.x);
          `stop;
        end
        cnt[obj.x]++;
      end
      for (int v = 1; v <= 7; v++) `check_tol(cnt[v], N / 7)
    end

    // --- T7: unbounded '$' range bounds ---
    begin
      automatic DistUnbounded obj = new();
      automatic int cnt_b_lo = 0;
      automatic int cnt_c_lo = 0;
      automatic int cnt_d_neg = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `check_range(obj.a, 100, 32'h7fffffff)
        if (obj.b > 7'd5 && obj.b < 7'd120) begin
          $write("%%Error: b=%0d outside valid ranges [0:5] [120:127]\n", obj.b);
          `stop;
        end
        if (obj.c > -100 && obj.c < 100) begin
          $write("%%Error: c=%0d outside valid ranges [-128:-100] [100:127]\n", obj.c);
          `stop;
        end
        if (obj.b <= 7'd5) cnt_b_lo++;
        if (obj.c < 0) cnt_c_lo++;
        if (obj.d < 0) cnt_d_neg++;
      end
      `check_tol(cnt_b_lo, N / 4)
      `check_tol(cnt_c_lo, N * 29 / 57)
      `check_tol(cnt_d_neg, N / 2)
    end

    // --- T8: signed range spanning zero {[-5:5] := 1, 100 := 1} ---
    // total weight = 11+1 = 12, x == 100 expected N/12
    begin
      automatic DistSignedSpan obj = new();
      automatic int cnt_100 = 0;
      automatic int cnt_y_100 = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x != 100) `check_range(obj.x, -5, 5)
        if (obj.y != 100) `check_range(obj.y, -5, 5)
        if (obj.x == 100) cnt_100++;
        if (obj.y == 100) cnt_y_100++;
      end
      `check_tol(cnt_100, N / 12)
      `check_tol(cnt_y_100, N / 12)
    end

    // --- T9: ranges of all 2^64 values ---
    begin
      automatic DistFull64 obj = new();
      automatic int cnt_x_hi = 0;
      automatic int cnt_sx_neg = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x[63]) cnt_x_hi++;
        if (obj.sx < 0) cnt_sx_neg++;
      end
      `check_tol(cnt_x_hi, N / 2)
      `check_tol(cnt_sx_neg, N / 2)
    end

    // --- T10: signed expression wider than 64 bits ---
    begin
      automatic DistSignedWide obj = new();
      automatic int cnt_v_neg = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `check_range(obj.w, 3, 10)
        `check_range(obj.v, -5, 2)
        if (obj.v < 0) cnt_v_neg++;
      end
      `check_tol(cnt_v_neg, N * 5 / 8)
    end

    // --- T10b: bounds wider than 64 bits ---
    begin
      automatic DistWideBounds obj = new();
      automatic int cnt_x_5 = 0;
      automatic int cnt_y_hi = 0;
      automatic int cnt_z_20 = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x != 80'd5)
          `check_range(obj.x, 80'h1_0000_0000_0000_0000, 80'h1_0000_0000_0000_0003)
        if (obj.x == 80'd5) cnt_x_5++;
        `check_range(obj.y, 80'h1_0000_0000_0000_0000, 80'h1_ffff_ffff_ffff_ffff)
        if (obj.y[63]) cnt_y_hi++;
        if (obj.z != 80'd30) `checkd(obj.z, 80'd20);
        if (obj.z == 80'd20) cnt_z_20++;
      end
      `check_tol(cnt_x_5, N / 2)
      `check_tol(cnt_y_hi, N / 2)
      `check_tol(cnt_z_20, N / 4)
    end

    // --- T11: preserve narrow membership and wide thread RNG ---
    begin
      automatic DistDrawOnce #(32) narrow = new();
      automatic DistDrawOnce #(80) wide = new();
      int narrow_seed, wide_seed, reference_seed;
      int unsigned after_wide, without_wide;
      narrow.srandom(32'h31415926);
      wide.srandom(32'h31415926);
      narrow_seed = 32'h27182818;
      wide_seed = narrow_seed;
      void'($urandom(narrow_seed));
      randomize_result = narrow.randomize();
      `checkd(randomize_result, 1);
      `check_range(narrow.x, 3, 10)
      reference_seed = wide_seed;
      void'($urandom(wide_seed));
      randomize_result = wide.randomize();
      `checkd(randomize_result, 1);
      after_wide = $urandom();
      void'($urandom(reference_seed));
      without_wide = $urandom();
      `check_range(wide.x, 3, 10)
      `checkd(after_wide, without_wide);
    end

    begin
      automatic DistCrossZero obj = new();
      int cnt[int];
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if ((obj.x < -1 || obj.x > 1) && obj.x != 5) begin
          $write("%%Error: x=%0d outside valid set\n", obj.x);
          `stop;
        end
        cnt[obj.x]++;
      end
      for (int v = -1; v <= 1; v++) `check_tol(cnt[v], N / 4)
      `check_tol(cnt[5], N / 4)
    end

    begin
      automatic DistCrossZeroLiteral obj = new();
      int cnt[int];
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if ((obj.x < -3 || obj.x > 2) && obj.x != 50) begin
          $write("%%Error: x=%0d outside valid set\n", obj.x);
          `stop;
        end
        cnt[int'(obj.x)]++;
      end
      for (int v = -3; v <= 2; v++) `check_tol(cnt[v], N / 8)
      `check_tol(cnt[50], N / 4)
    end

    begin
      automatic DistCrossZeroVar obj = new();
      int cnt[int];
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if ((obj.x < -2 || obj.x > 1) && obj.x != 5) begin
          $write("%%Error: x=%0d outside valid set\n", obj.x);
          `stop;
        end
        cnt[int'(obj.x)]++;
      end
      for (int v = -2; v <= 1; v++) `check_tol(cnt[v], N / 5)
      `check_tol(cnt[5], N / 5)
    end

    begin
      automatic DistCrossZeroDiv obj = new();
      int cnt[int];
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if ((obj.x < -2 || obj.x > 2) && obj.x != 9) begin
          $write("%%Error: x=%0d outside valid set\n", obj.x);
          `stop;
        end
        cnt[obj.x]++;
      end
      for (int v = -2; v <= 2; v++) `check_tol(cnt[v], N / 10)
      `check_tol(cnt[9], N / 2)
    end

    begin
      automatic DistFull64Signed obj = new();
      int negative;
      negative = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x < 0) negative++;
      end
      `check_tol(negative, N / 2)
    end

    begin
      automatic DistFull64Var obj = new();
      int five;
      int high;
      five = 0;
      high = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x == 5) five++;
        else if (obj.x[63]) high++;
      end
      `check_tol(five, N / 2)
      `check_tol(high, N / 4)
    end

    begin
      automatic DistEmptyRange obj = new();
      int cnt[int];
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x != 5 && obj.x != 7) begin
          $write("%%Error: x=%0d outside valid set\n", obj.x);
          `stop;
        end
        cnt[obj.x]++;
      end
      `check_tol(cnt[5], N / 4)
      `check_tol(cnt[7], N * 3 / 4)
    end

    begin
      automatic DistRandBounds obj = new();
      int in_range;
      in_range = 0;
      repeat (N / 2) begin
        obj.c_swap.constraint_mode(1);
        obj.c.constraint_mode(0);
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        obj.c_swap.constraint_mode(0);
        obj.c.constraint_mode(1);
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x != 100) begin
          if (obj.x < obj.y || obj.x > obj.z) begin
            $write("%%Error: x=%0d outside [%0d:%0d]\n", obj.x, obj.y, obj.z);
            `stop;
          end
          in_range++;
        end
      end
      `check_tol(in_range, N / 4)
    end

    begin
      automatic DistWideFull64Var obj = new();
      int five;
      five = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x == 5) five++;
        else `checkd(obj.x[64], 1'b0);
      end
      `check_tol(five, N / 2)
    end

    begin
      automatic DistWideFull64VarEach obj = new();
      int in_range;
      in_range = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x[127:64] == 0) in_range++;
      end
      `check_tol(in_range, N / 2)
    end

    begin
      automatic DistConstFull64Pair obj = new();
      int five;
      five = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x == 5) five++;
      end
      `check_tol(five, N / 2)
    end

    begin
      automatic DistEmptyRangeBound obj = new();
      int five;
      five = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x == 5) five++;
        else `checkd(obj.x >= 10 && obj.x <= 19, 1'b1);
      end
      `check_tol(five, N / 2)
    end

    begin
      automatic SolvedSpan obj = new();
      int hundred[2];
      hundred = '{0, 0};
      for (int i = 0; i < 2 * NS; ++i) begin
        obj.span = (i % 2 == 0) ? 0 : 3;
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x == 100) hundred[i%2]++;
        else `checkd(obj.x >= obj.y && obj.x <= obj.z, 1'b1);
      end
      `check_p(hundred[0], NS, 1, 2)
      `check_p(hundred[1], NS, 1, 5)
    end
    begin
      automatic SolvedLast obj = new();
      int hundred[2];
      hundred = '{0, 0};
      for (int i = 0; i < 2 * NS; ++i) begin
        obj.lo = (i % 2 == 0) ? 7'd47 : 7'd50;
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x == 100) hundred[i%2]++;
        else `checkd(obj.x >= obj.lo && obj.x <= 50, 1'b1);
      end
      `check_p(hundred[0], NS, 1, 2)
      `check_p(hundred[1], NS, 4, 5)
    end
    begin
      automatic SolvedMiddle obj = new();
      int inRange[2];
      inRange = '{0, 0};
      for (int i = 0; i < 2 * NS; ++i) begin
        obj.lo = (i % 2 == 0) ? -6 : 8;
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x != 100 && obj.x != 200) begin
          `checkd(obj.x >= obj.lo && obj.x <= 9, 1'b1);
          inRange[i%2]++;
        end
      end
      `check_p(inRange[0], NS, 4, 5)
      `check_p(inRange[1], NS, 1, 3)
    end
    begin
      automatic SolvedWeightZero obj = new();
      int hundred[2];
      hundred = '{0, 0};
      for (int i = 0; i < 2 * NS; ++i) begin
        obj.wt = (i % 2 == 0) ? 0 : 1;
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x == 100) hundred[i%2]++;
        else if (obj.x != 101) `checkd(obj.wt != 0 && obj.x >= 10 && obj.x <= 13, 1'b1);
      end
      `check_p(hundred[0], NS, 2, 5)
      `check_p(hundred[1], NS, 2, 9)
    end
    begin
      automatic SolvedWide64 obj = new();
      int five[2];
      five = '{0, 0};
      for (int i = 0; i < 2 * NS; ++i) begin
        obj.lo = (i % 2 == 0) ? ~64'd2 : ~64'd0;
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x == 5) five[i%2]++;
        else `checkd(obj.x >= obj.lo, 1'b1);
      end
      `check_p(five[0], NS, 1, 4)
      `check_p(five[1], NS, 1, 2)
    end
    begin
      automatic SolvedNoValue obj = new();
      int count[2];
      count = '{0, 0};
      for (int i = 0; i < 2 * NS; ++i) begin
        obj.lo = (i % 2 == 0) ? 20 : 2;
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (i % 2 == 0) begin
          `checkd(obj.x == 14 || obj.x == 15, 1'b1);
          if (obj.x == 14) count[0]++;
        end else if (obj.x != 14 && obj.x != 15) begin
          `checkd(obj.x >= 2 && obj.x <= 9, 1'b1);
          count[1]++;
        end
      end
      `check_p(count[0], NS, 1, 4)
      `check_p(count[1], NS, 2, 3)
    end
    begin
      automatic SolvedNoValueSigned obj = new();
      int count[2];
      count = '{0, 0};
      for (int i = 0; i < 2 * NS; ++i) begin
        obj.lo = (i % 2 == 0) ? -20 : -6;
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (i % 2 == 0) begin
          `checkd(obj.x == 5 || obj.x == 6, 1'b1);
          if (obj.x == 5) count[0]++;
        end else if (obj.x != 5 && obj.x != 6) begin
          `checkd(obj.x >= -6 && obj.x <= -3, 1'b1);
          count[1]++;
        end
      end
      `check_p(count[0], NS, 1, 4)
      `check_p(count[1], NS, 1, 2)
    end
    begin
      automatic SolvedFree obj = new();
      repeat (NS / 10) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.x == 100 || (obj.x >= obj.y && obj.x <= obj.z), 1'b1);
      end
    end
    begin
      automatic SolvedOnly obj = new();
      automatic SolvedOnlyZero objz = new();
      repeat (NS / 10) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.x >= obj.y && obj.x <= obj.z, 1'b1);
        randomize_result = objz.randomize();
        `checkd(randomize_result, 1);
        `checkd(objz.x >= objz.y && objz.x <= objz.z, 1'b1);
      end
    end

    // --- '$' upper bound on a part-select ---
    // Nonzero values are uniform over [1:2**20-1], so half of them are in the upper half
    begin
      automatic DistUnboundedSlice obj = new();
      automatic int cnt_zero = 0;
      automatic int cnt_upper = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x[63:44] == 0) cnt_zero++;
        if (obj.x[63:44] >= 20'h80000) cnt_upper++;
      end
      `check_tol(cnt_zero, N / 2)
      `check_tol(cnt_upper, N / 4)
    end

    // --- '$' bounds of a signed type ---
    // Uniform within each equally likely half, so each quarter of the type is N/4
    // cnt[q] = count of x in [-2**14 + q*2**13 : -2**14 + (q+1)*2**13 - 1]
    begin
      automatic DistUnboundedSigned obj = new();
      int cnt[4];
      foreach (cnt[q]) cnt[q] = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        cnt[(obj.x+16384)/8192]++;
      end
      foreach (cnt[q]) `check_tol(cnt[q], N / 4)
    end

    // --- ':=' on '$'-bounded ranges ---
    // Each of the 128 values is equally likely, so [0:31] gets a quarter of the samples
    begin
      automatic DistUnboundedEach obj = new();
      automatic int cnt_low = 0;
      repeat (N) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.x <= 31) cnt_low++;
      end
      `check_tol(cnt_low, N / 4)
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
