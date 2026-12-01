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

// 8 and 20 take 40% each, [0:30] 10% (uniform), [30:$] 10% (uniform over 2^128 - 30 values)
class Mixed128;
  rand bit [127:0] v;
  constraint k {v dist {8 :/ 40, 20 :/ 40, [0 : 30] :/ 10, [30 : $] :/ 10};}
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
    // The reported shape, in a few calls
    begin
      automatic Mixed128 obj = new;
      repeat (20) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
      end
    end

    // Mixed128 over 1000 calls: 8 and 20 each expect 403.2 (P(outside [330:480]) = 1.2e-6),
    // the other values of [0:30] 93.5 (P(outside [45:150]) = 7e-9), and [31:$] 100
    // (P(outside [50:160]) = 4e-9). The values above 30 spread over all 128 bits: bit 127 is
    // set in half of them, so at least 10 and at most all but 10 (P(fail) = 5.6e-6 for 50 of
    // them, 3e-18 for the 100 expected).
    begin
      automatic Mixed128 obj = new;
      automatic int n8 = 0, n20 = 0, nlow = 0, nhigh = 0, ntop = 0;
      repeat (1000) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.v == 8) n8++;
        else if (obj.v == 20) n20++;
        else if (obj.v <= 30) nlow++;
        else begin
          nhigh++;
          if (obj.v[127]) ntop++;
        end
      end
      `check_range(n8, 330, 480);
      `check_range(n20, 330, 480);
      `check_range(nlow, 45, 150);
      `check_range(nhigh, 50, 160);
      `check_range(ntop, 10, nhigh - 10);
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
