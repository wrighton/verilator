// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// Dist ranges of more than 2^64 values, with constant bounds ($ is the maximum of the type,
// or its minimum as a lower bound). Count bounds hold for an ideal sampler: each row states
// the probability of a false failure, from binomial tails, and all rows together stay below
// 5e-6.

class Cls;
  rand bit [71:0] x;
  // A single value outside both ranges; each range holds 2**71 values,
  // and they overlap in their halves [72'h80 << 64 : (72'hc0 << 64) - 1]
  constraint c {
    x dist {
      72'h5 := 1,
      [72'h40_0000_0000_0000_0000 : 72'hbf_ffff_ffff_ffff_ffff] :/ 2,
      [72'h80_0000_0000_0000_0000 : 72'hff_ffff_ffff_ffff_ffff] :/ 2
    };
  }
endclass

// All 2^128 values
class Full128;
  rand bit [127:0] u;
  constraint k {u dist {[0 : $] :/ 1};}
endclass

// := weights each of the 2^100 - 1 values of the range, so 0 is drawn with chance 2^-100
class Scaled100;
  rand bit [99:0] w;
  constraint k {w dist {0 := 1, [1 : $] := 1};}
endclass

// :/ weights the range as a whole: 7 and the range take half each
class Whole100;
  rand bit [99:0] m;
  constraint k {m dist {7 := 1, [100'h1_0000_0000_0000_0000 : $] :/ 1};}
endclass

// Signed: the 2^99 negative values take a quarter, the 2^99 others three quarters
class Signed100;
  rand bit signed [99:0] s;
  constraint k {s dist {[$ : -1] :/ 1, [0 : $] :/ 3};}
endclass

module t;
  int randomize_result;

  initial begin
    begin
      automatic Cls obj = new;
      automatic int count[4] = '{default: 0};
      automatic int top = 0;
      automatic bit seen[4][4];
      automatic real chi = 0;
      automatic real e[4] = '{200.0, 200.0, 400.0, 200.0};
      for (int i = 0; i < 1000; ++i) begin
        if (obj.randomize() != 1) `stop;
        // x[71:70]: 0 the single value, 1 first range only, 2 both ranges, 3 second range only
        if (obj.x[71:70] == 0 && obj.x != 72'h5) `stop;
        count[obj.x[71:70]]++;
        seen[obj.x[71:70]][obj.x[69:68]] = 1;
        if (obj.x[71]) ++top;
      end
      // Weights 1 : 1 : 1 + 1 : 1 (weights of the overlap add)
      // Chi-square, 3 degrees of freedom; a correct draw exceeds 30.7 with probability about 1e-6
      for (int k = 0; k < 4; ++k) chi += (count[k] - e[k]) * (count[k] - e[k]) / e[k];
      if (chi > 30.7) `stop;
      // Top bit set in 3/5 of the draws
      // Chi-square, 1 degree of freedom; a correct draw exceeds 24.0 with probability about 1e-6
      chi = (top - 600.0) ** 2 / 600.0 + (top - 600.0) ** 2 / 400.0;
      if (chi > 24.0) `stop;
      // Bits above bit 63 vary within each range part
      for (int k = 1; k < 4; ++k)
        for (int v = 0; v < 4; ++v)
          if (!seen[k][v]) `stop;
    end

    // Full128 over 200 calls: bit 127 is set in half (P(outside [60:140]) = 6e-9)
    begin
      automatic Full128 obj = new;
      automatic int ntop = 0;
      repeat (200) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.u[127]) ntop++;
      end
      `check_range(ntop, 60, 140);
    end

    // Scaled100 over 200 calls: 0 never drawn (P(fail) = 200 * 2^-100); with the range
    // weighted as a whole it would be drawn half the time
    begin
      automatic Scaled100 obj = new;
      repeat (200) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.w == 0) `stop;
      end
    end

    // Whole100 over 400 calls: 7 is drawn in half (P(outside [140:260]) = 1e-9), the others
    // are at least 2^64
    begin
      automatic Whole100 obj = new;
      automatic int n7 = 0;
      repeat (400) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.m == 7) n7++;
        else if (obj.m < 100'h1_0000_0000_0000_0000) `stop;
      end
      `check_range(n7, 140, 260);
    end

    // Signed100 over 400 calls: a quarter negative (P(outside [55:150]) = 2e-8), and the
    // negative values reach below -2^64 (each misses with chance 2^-35)
    begin
      automatic Signed100 obj = new;
      automatic int nneg = 0, nfar = 0;
      repeat (400) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.s < 0) begin
          nneg++;
          if (obj.s < -100'sh1_0000_0000_0000_0000) nfar++;
        end
      end
      `check_range(nneg, 55, 150);
      `check_range(nfar, 1, nneg);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
