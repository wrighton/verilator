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

// Dist ranges with bounds wider than 64 bits that are not constant, on an expression as wide.
// Count bounds hold for an ideal sampler: each row states the probability of a false failure,
// and all rows together stay below 1e-5.

class Narrow;
  rand bit [79:0] x;
  bit [79:0] lo = 3;
  bit [79:0] hi = 10;
  constraint c_x {x dist {[lo : hi] := 1};}
endclass

class Above64;
  rand bit [99:0] z;
  bit [99:0] lo = 100'h40_0000_0000_0000_0000;
  bit [99:0] hi = 100'h40_0000_0000_0000_0005;
  constraint c_z {z dist {[lo : hi] :/ 1};}
endclass

class Reversed;
  rand bit [79:0] x;
  bit [79:0] lo = 10;
  bit [79:0] hi = 3;
  constraint c_x {x dist {[lo : hi] := 1, 80'd20 := 1, 80'd30 := 3};}
endclass

// := weights each of the 2^70 values of the range, so 0 is drawn with chance 2^-70
class Scaled;
  rand bit [99:0] z;
  bit [99:0] lo = 1;
  bit [99:0] hi = 100'h40_0000_0000_0000_0000;
  constraint c_z {z dist {[lo : hi] := 1, 100'd0 := 1};}
endclass

// :/ weights all 2^100 values as a whole: 5 and the range take half each
class Full;
  rand bit [99:0] z;
  bit [99:0] lo = 0;
  bit [99:0] hi = '1;
  constraint c_z {z dist {[lo : hi] :/ 1, 100'd5 :/ 1};}
endclass

class Signed;
  rand bit signed [79:0] s;
  bit signed [79:0] lo = -5;
  bit signed [79:0] hi = 2;
  constraint c_s {s dist {[lo : hi] :/ 1};}
endclass

// A narrower expression, compared at the width of its bounds
class NarrowExpr;
  rand bit [7:0] n;
  bit [99:0] lo = 5;
  // verilator lint_off WIDTHEXPAND
  constraint c_n {n dist {[lo : 20] :/ 1};}
  // verilator lint_on WIDTHEXPAND
endclass

module t;
  int randomize_result;

  initial begin
    // Each of the 8 values is drawn in 200 draws (P(fail) = 2e-11)
    begin
      automatic Narrow obj = new;
      automatic int seen[int];
      repeat (200) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `check_range(obj.x, 3, 10);
        seen[int'(obj.x)] = 1;
      end
      `checkd(seen.size(), 8);
    end

    // Values above 2^64: each of the 6 is drawn in 200 draws (P(fail) = 1e-15)
    begin
      automatic Above64 obj = new;
      automatic int seen[bit [99:0]];
      repeat (200) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.z < obj.lo || obj.z > obj.hi) `stop;
        seen[obj.z] = 1;
      end
      `checkd(seen.size(), 6);
    end

    // A reversed range holds no value, so has no weight: 20 is drawn in a quarter of 400, by
    // the weights 1 and 3 alone (P(outside [60:140]) = 4e-6)
    begin
      automatic Reversed obj = new;
      automatic int n20 = 0;
      repeat (400) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.x == 20 || obj.x == 30, 1'b1);
        if (obj.x == 20) n20++;
      end
      `check_range(n20, 60, 140);
    end

    // 0 is never drawn (P(fail) = 200 * 2^-70); with the range weighted as a whole it would be
    // drawn half the time
    begin
      automatic Scaled obj = new;
      repeat (200) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.z == 0) `stop;
      end
    end

    // 5 is drawn in half of 400 (P(outside [140:260]) = 1e-9); the other values spread over
    // all 100 bits: bit 99 is set in at least 10 and at most all but 10 (P(fail) < 1e-20 for
    // 140 or more of them)
    begin
      automatic Full obj = new;
      automatic int n5 = 0, nother = 0, ntop = 0;
      repeat (400) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        if (obj.z == 5) n5++;
        else begin
          nother++;
          if (obj.z[99]) ntop++;
        end
      end
      `check_range(n5, 140, 260);
      `check_range(ntop, 10, nother - 10);
    end

    // Signed: each of the 8 values of [-5:2] is drawn in 200 draws (P(fail) = 2e-11)
    begin
      automatic Signed obj = new;
      automatic int seen[int];
      repeat (200) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `check_range(obj.s, -5, 2);
        seen[int'(obj.s)] = 1;
      end
      `checkd(seen.size(), 8);
    end

    // Each of the 16 values of [5:20] is drawn in 300 draws (P(fail) = 6e-8)
    begin
      automatic NarrowExpr obj = new;
      automatic int seen[int];
      repeat (300) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `check_range(obj.n, 5, 20);
        seen[int'(obj.n)] = 1;
      end
      `checkd(seen.size(), 16);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
