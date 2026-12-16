// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_within(gotv,lov,hiv) do if ((gotv) < (lov) || (gotv) > (hiv)) begin $write("%%Error: %s:%0d:  got=%0d not in [%0d:%0d]\n", `__FILE__,`__LINE__, (gotv), (lov), (hiv)); `stop; end while(0);
// verilog_format: on

// A random variable of any width whose only constraints bound it, by constants or state, takes
// a value uniform between the bounds without the solver, which this test's run does not have

class Wide;
  rand bit [109:0] value;
  bit [109:0] lo;
  bit [109:0] hi;
  constraint bound_c {value inside {[lo : hi]};}
endclass

module t;
  localparam int N = 2000;
  // Draws per class of a uniformity row, and the counts allowed, about 4.7 sigma
  localparam int PER_CLASS = 1000;
  localparam int CLASS_MIN = 850;
  localparam int CLASS_MAX = 1150;

  bit [109:0] w110;
  bit signed [109:0] s110;
  int counts[9];
  int high;
  int result;

  initial begin
    // The whole range of each width, the costliest to solve
    begin
      bit [63:0] w64;
      bit [64:0] w65;
      bit [127:0] w128;
      high = 0;
      for (int i = 0; i < N; ++i) begin
        result = std::randomize(w64) with {w64 inside {[0 : {64{1'b1}}]};};
        `checkd(result, 1);
        high += int'(w64[63]);
      end
      `check_within(high, N / 2 - 200, N / 2 + 200);
      high = 0;
      for (int i = 0; i < N; ++i) begin
        result = std::randomize(w65) with {w65 inside {[0 : {65{1'b1}}]};};
        `checkd(result, 1);
        high += int'(w65[64]);
      end
      `check_within(high, N / 2 - 200, N / 2 + 200);
      high = 0;
      for (int i = 0; i < N; ++i) begin
        result = std::randomize(w128) with {w128 inside {[0 : {128{1'b1}}]};};
        `checkd(result, 1);
        high += int'(w128[127]);
      end
      `check_within(high, N / 2 - 200, N / 2 + 200);
    end
    // Uniform in each of 8 classes of the top bits of the whole range
    begin
      counts = '{default: 0};
      for (int i = 0; i < 8 * PER_CLASS; ++i) begin
        result = std::randomize(
            w110
        ) with {
          w110 >= 0;
          w110 <= {110{1'b1}};
        };
        `checkd(result, 1);
        ++counts[int'(w110[109:107])];
      end
      for (int c = 0; c < 8; ++c) `check_within(counts[c], CLASS_MIN, CLASS_MAX);
    end
    // Uniform in each of 9 classes of a range past the low 64 bits whose size is no power of 2
    begin
      counts = '{default: 0};
      for (int i = 0; i < 9 * PER_CLASS; ++i) begin
        result = std::randomize(
            w110
        ) with {
          w110 inside {[110'd1 << 105 : (110'd1 << 105) + (110'd9 << 100) - 1]};
        };
        `checkd(result, 1);
        ++counts[int'((w110-(110'd1<<105))>>100)];
      end
      for (int c = 0; c < 9; ++c) `check_within(counts[c], CLASS_MIN, CLASS_MAX);
    end
    // Exclusive bounds, each value between them
    begin
      counts = '{default: 0};
      for (int i = 0; i < 200; ++i) begin
        result = std::randomize(
            w110
        ) with {
          w110 > (110'd5 << 90);
          w110 < (110'd5 << 90) + 3;
        };
        `checkd(result, 1);
        `check_within(w110, (110'd5 << 90) + 1, (110'd5 << 90) + 2);
        ++counts[int'(w110-(110'd5<<90))];
      end
      `check_within(counts[1], 50, 150);
      `check_within(counts[2], 50, 150);
    end
    // A lower bound alone leaves the bits above it free
    begin
      high = 0;
      for (int i = 0; i < N; ++i) begin
        result = std::randomize(w110) with {w110 >= (110'd3 << 108);};
        `checkd(result, 1);
        `checkd(w110[109:108], 2'd3);
        high += int'(w110[107]);
      end
      `check_within(high, N / 2 - 200, N / 2 + 200);
    end
    // One value
    begin
      result = std::randomize(w110) with {w110 inside {[110'h1234 << 80 : 110'h1234 << 80]};};
      `checkd(result, 1);
      `checkh(w110, 110'h1234 << 80);
    end
    // A bound within the low 64 bits with one past them
    begin
      for (int i = 0; i < 200; ++i) begin
        result = std::randomize(
            w110
        ) with {
          w110 inside {[5 : 1000]};
          w110 <= {110{1'b1}};
        };
        `checkd(result, 1);
        `check_within(w110, 5, 1000);
      end
    end
    // Bounds of state, within the low 64 bits or past them in turn
    begin
      bit [109:0] lo_s;
      bit [109:0] hi_s;
      for (int i = 0; i < 400; ++i) begin
        lo_s = (i % 2 != 0) ? (110'd7 << 100) : 110'd10;
        hi_s = (i % 2 != 0) ? (110'd8 << 100) : 110'd20;
        result = std::randomize(w110) with {w110 inside {[lo_s : hi_s]};};
        `checkd(result, 1);
        `check_within(w110, lo_s, hi_s);
      end
    end
    // Bounds whose low words borrow and carry between them
    begin
      bit [109:0] lo_s;
      bit [109:0] hi_s;
      lo_s = (110'd3 << 64) + 110'hffff_fff0;
      hi_s = (110'd3 << 64) + 110'h1_0000_0010;
      counts = '{default: 0};
      for (int i = 0; i < 400; ++i) begin
        result = std::randomize(w110) with {w110 inside {[lo_s : hi_s]};};
        `checkd(result, 1);
        `check_within(w110, lo_s, hi_s);
        ++counts[int'(w110-lo_s>=16)];
      end
      `check_within(counts[0], 100, 300);
      `check_within(counts[1], 100, 300);
    end
    // A signed variable over its whole range, uniform in each of 8 classes of its top bits
    begin
      counts = '{default: 0};
      for (int i = 0; i < 8 * PER_CLASS; ++i) begin
        result = std::randomize(s110) with {s110 inside {[110'sh1 << 109 : ~(110'sh1 << 109)]};};
        `checkd(result, 1);
        ++counts[int'(s110[109:107])];
      end
      for (int c = 0; c < 8; ++c) `check_within(counts[c], CLASS_MIN, CLASS_MAX);
    end
    // A signed interval across zero, uniform in each of 9 classes
    begin
      counts = '{default: 0};
      for (int i = 0; i < 9 * PER_CLASS; ++i) begin
        result = std::randomize(
            s110
        ) with {
          s110 >= -(110'sd3 << 100);
          s110 < (110'sd6 << 100);
        };
        `checkd(result, 1);
        `check_within(s110, -(110'sd3 << 100), (110'sd6 << 100) - 1);
        ++counts[int'((s110+(110'sd3<<100))>>>100)];
      end
      for (int c = 0; c < 9; ++c) `check_within(counts[c], CLASS_MIN, CLASS_MAX);
    end
    // A signed upper bound alone leaves every negative value
    begin
      high = 0;
      for (int i = 0; i < 400; ++i) begin
        result = std::randomize(s110) with {s110 <= 110'sd5;};
        `checkd(result, 1);
        `check_within(s110, 110'sh1 << 109, 110'sd5);
        high += int'(s110 < 0);
      end
      `check_within(high, 390, 400);
    end
    // Bounds compared wider than the variable: past its values, an upper bound holds every value
    // and a lower bound none
    begin
      bit [64:0] w65;
      bit [1171:0] w1172;
      bit [72:0] big65;
      bit [117:0] big110;
      bit [1179:0] big1172;
      big65 = 73'd1 << 69;
      big110 = 118'd1 << 114;
      big1172 = 1180'd1 << 1176;
      high = 0;
      for (int i = 0; i < 200; ++i) begin
        result = std::randomize(w65) with {73'(w65) <= (73'd1 << 69);};
        `checkd(result, 1);
        high += int'(w65[64]);
        result = std::randomize(w110) with {118'(w110) < big110;};
        `checkd(result, 1);
        high += int'(w110[109]);
        result = std::randomize(w1172) with {1180'(w1172) <= big1172;};
        `checkd(result, 1);
        high += int'(w1172[1171]);
      end
      `check_within(high, 300 - 75, 300 + 75);
      for (int i = 0; i < 100; ++i) begin
        result = std::randomize(w110) with {118'(w110) <= 118'd1000;};
        `checkd(result, 1);
        `checkd(w110 <= 1000, 1'b1);
      end
      w65 = 65'd42;
      w110 = 110'd42;
      w1172 = 1172'd42;
      result = std::randomize(w65) with {73'(w65) >= big65;};
      `checkd(result, 0);
      result = std::randomize(w110) with {118'(w110) > (118'd1 << 114);};
      `checkd(result, 0);
      result = std::randomize(w1172) with {1180'(w1172) >= big1172;};
      `checkd(result, 0);
      `checkd(w65, 65'd42);
      `checkd(w110, 110'd42);
      `checkd(w1172, 1172'd42);
    end
    // And of a signed variable, past its values either way
    begin
      high = 0;
      for (int i = 0; i < 200; ++i) begin
        result = std::randomize(
            s110
        ) with {
          118'(s110) >= -(118'sd1 << 114);
          118'(s110) < (118'sd1 << 114);
        };
        `checkd(result, 1);
        high += int'(s110 < 0);
      end
      `check_within(high, 100 - 50, 100 + 50);
      // Within its values, a signed bound compared wider is its own value
      for (int i = 0; i < 200; ++i) begin
        result = std::randomize(s110) with {118'(s110) >= -118'sd5;};
        `checkd(result, 1);
        `checkd(s110 >= -110'sd5, 1'b1);
      end
      s110 = 110'sd42;
      result = std::randomize(s110) with {118'(s110) < -(118'sd1 << 114);};
      `checkd(result, 0);
      `checkd(s110, 110'sd42);
    end
    // A single value within the low 64 bits beside a bound past them, and a variable of a single
    // value past them beside another free variable
    begin
      bit [64:0] w65;
      int changed;
      bit [64:0] prev;
      for (int i = 0; i < 100; ++i) begin
        w110 = 110'd42;
        result = std::randomize(
            w110
        ) with {
          w110 inside {[110'd9 : 110'd9]};
          w110 <= {110{1'b1}};
        };
        `checkd(result, 1);
        `checkd(w110, 110'd9);
      end
      changed = 0;
      prev = 0;
      for (int i = 0; i < 100; ++i) begin
        result = std::randomize(
            w110, w65
        ) with {
          w110 inside {[110'd5 << 100 : 110'd5 << 100]};
          w65 <= 65'd1000;
        };
        `checkd(result, 1);
        `checkh(w110, 110'd5 << 100);
        `checkd(w65 <= 1000, 1'b1);
        changed += int'(w65 != prev);
        prev = w65;
      end
      `check_within(changed, 90, 100);
    end
    // A class's variable
    begin
      Wide obj;
      obj = new;
      obj.lo = 110'd1 << 100;
      obj.hi = {110{1'b1}};
      high = 0;
      for (int i = 0; i < N; ++i) begin
        result = obj.randomize();
        `checkd(result, 1);
        `check_within(obj.value, obj.lo, obj.hi);
        high += int'(obj.value[109]);
      end
      `check_within(high, N / 2 - 200, N / 2 + 200);
    end
    // No value between the bounds: the solver reports it, and the value is kept
    begin
      w110 = 110'd42;
      result = std::randomize(
          w110
      ) with {
        w110 > (110'd1 << 100);
        w110 < (110'd1 << 100) + 1;
      };
      `checkd(result, 0);
      `checkd(w110, 110'd42);
    end
    // An empty interval within the low 64 bits, and an exclusive bound at the end of the range
    begin
      bit [109:0] lo_n;
      bit [109:0] hi_n;
      bit signed [109:0] smax;
      lo_n = 110'd10;
      hi_n = 110'd5;
      result = std::randomize(
          w110
      ) with {
        w110 inside {[lo_n : hi_n]};
        w110 >= (110'd1 << 100);
      };
      `checkd(result, 0);
      `checkd(w110, 110'd42);
      hi_n = {110{1'b1}};
      result = std::randomize(w110) with {w110 > hi_n;};
      `checkd(result, 0);
      `checkd(w110, 110'd42);
      s110 = 110'sd42;
      smax = ~(110'sh1 << 109);
      result = std::randomize(s110) with {s110 > smax;};
      `checkd(result, 0);
      `checkd(s110, 110'sd42);
      smax = 110'sh1 << 109;
      result = std::randomize(s110) with {s110 < smax;};
      `checkd(result, 0);
      `checkd(s110, 110'sd42);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
