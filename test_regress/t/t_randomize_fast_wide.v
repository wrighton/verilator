// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// A count of draws is within 200 of what the weights give
`define check_near(gotv,expv) do if ((gotv) < (expv) - 200 || (gotv) > (expv) + 200) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d+-200\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Randomized without the solver: the tests run without one, so a call that needs it returns 0

// Weighted items at the upper end of the type; what c_min takes from an item leaves its weight
class Cls1;
  bit [39:0] a;
  rand bit [39:0] b;
  constraint c_items {
    b dist {
      [a - 105 : a - 95] :/ 2,
      [a - 9 : a] := 1,
      a - 30 := 4,
      [a - 20 : a - 15] := 0,
      [a - 94 : a - 60] :/ 6
    };
  }
  constraint c_min {b >= a - 98;}
endclass

// Items that share values add up
class Cls2;
  rand bit [44:0] e;
  constraint c_items {
    e dist {
      [45'd10 : 45'd19] := 2,
      [45'd15 : 45'd24] := 1,
      45'd17 := 10
    };
  }
endclass

// The first item weighs 2**64 - 1 as a whole, the other one an eighth of it; three values are legal
class Cls3;
  rand bit [63:0] y;
  rand bit [63:0] z;
  constraint c_items {
    y dist {
      [64'd1 : 64'hffff_ffff_ffff_ffff] := 1,
      64'd0 := 64'h2000_0000_0000_0000
    };
  }
  constraint c_three {y inside {64'd0, 64'd6, 64'h8000_0000_0000_0000};}
  constraint c_z {z == 64'd99;}
endclass

module t_wide;
  localparam int N = 6000;

  // Every value from low to high comes, no other
  task automatic draw_all(longint low, longint high);
    longint value;
    int ok;
    bit [7:0] seen = 0;
    repeat (200) begin
      ok = std::randomize(value) with {value inside {[low : high]};};
      `checkd(ok, 1);
      `checkd(value >= low && value <= high, 1'b1);
      seen[int'(value - low)] = 1;
    end
    `checkd(int'($countones(seen)), int'(high - low) + 1);
  endtask

  task automatic draw_none(longint low, longint high);
    longint value = 64'sd1234;
    int ok;
    ok = std::randomize(value) with {value inside {[low : high]};};
    `checkd(ok, 0);
    `checkd(value, 64'sd1234);
  endtask

  initial begin
    Cls1 obj1;
    Cls2 obj2;
    Cls3 obj3;
    bit [48:0] e;
    bit [63:0] free;
    bit [63:0] tied;
    bit [63:0] offset;
    bit [63:0] whole;
    bit [63:0] none;
    int ok;
    int hits[5];

    begin
      automatic bit [63:0] v, a, b, lo2, hi2, lo, hi;
      automatic int ok, n1 = 0, n2 = 0;

      // Bounds known only at run time: near 0, at the top end of the type, and the whole span
      a = 64'd3 + 64'($urandom_range(0, 7));
      b = a + 64'd1000;
      lo2 = 64'hffff_ffff_ffff_0000 + 64'($urandom_range(0, 7));
      hi2 = 64'hffff_ffff_ffff_fff0 + 64'($urandom_range(0, 7));
      lo = 64'($urandom_range(0, 0));
      hi = ~lo;

      // A dist of the range near 0 and the range at the top end, weights 5 : 2
      repeat (7000) begin
        ok = std::randomize(v) with {v dist {[a : b] :/ 5, [lo2 : hi2] :/ 2};};
        `checkd(ok, 1);
        if (v >= a && v <= b) ++n1;
        else if (v >= lo2 && v <= hi2) ++n2;
        else `stop;
      end
      if (n1 < 4800 || n1 > 5200) `checkd(n1, 5000);
      if (n2 < 1800 || n2 > 2200) `checkd(n2, 2000);

      // Between two bounds that span the whole type; the middle half gets half the values
      n1 = 0;
      repeat (4000) begin
        ok = std::randomize(v) with {v >= lo; v <= hi;};
        `checkd(ok, 1);
        if (v >= 64'h4000_0000_0000_0000 && v < 64'hc000_0000_0000_0000) ++n1;
      end
      if (n1 < 1800 || n1 > 2200) `checkd(n1, 2000);

    end

    // Shares 2 and 4 of 35 from the second value to the last of the two overlapping items
    obj1 = new;
    obj1.a = '1;
    hits = '{0, 0, 0, 0, 0};
    repeat (N) begin
      ok = obj1.randomize();
      `checkd(ok, 1);
      if (obj1.b > obj1.a - 10) ++hits[0];
      else if (obj1.b == obj1.a - 30) ++hits[1];
      else if (obj1.b >= obj1.a - 94 && obj1.b <= obj1.a - 60) ++hits[2];
      else if (obj1.b >= obj1.a - 98 && obj1.b <= obj1.a - 95) ++hits[3];
      else ++hits[4];
    end
    `check_near(hits[0], 10 * N / 22);
    `check_near(hits[1], 4 * N / 22);
    `check_near(hits[2], 6 * N / 22);
    `check_near(hits[3], 2 * N / 22);
    `checkd(hits[4], 0);

    // 5 values weigh 2, 5 weigh 3, one of these 10 more, 5 weigh 1: 40 together
    obj2 = new;
    hits = '{0, 0, 0, 0, 0};
    repeat (N) begin
      ok = obj2.randomize();
      `checkd(ok, 1);
      `checkd(obj2.e inside {[45'd10 : 45'd24]}, 1'b1);
      if (obj2.e < 15) ++hits[0];
      else if (obj2.e == 17) ++hits[1];
      else if (obj2.e < 20) ++hits[2];
      else ++hits[3];
    end
    `check_near(hits[0], 10 * N / 40);
    `check_near(hits[1], 13 * N / 40);
    `check_near(hits[2], 12 * N / 40);
    `check_near(hits[3], 5 * N / 40);

    // Overlapping items of an inside, without one value that two of them have
    hits = '{0, 0, 0, 0, 0};
    repeat (300) begin
      ok = std::randomize(e) with {
        e != 49'h1_0000_0000_0003;
        e inside {[49'h1_0000_0000_0000 : 49'h1_0000_0000_0004],
                     [49'h1_0000_0000_0003 : 49'h1_0000_0000_0005], 49'd8};
      };
      `checkd(ok, 1);
      if (e != 8) begin
        `checkd(e[48:3], 46'h2000_0000_0000);
        `checkd(e[2:0] inside {0, 1, 2, 4, 5}, 1'b1);
      end
      ++hits[e == 8 ? 0 : e[2:0] < 3 ? 1 : 2];
    end
    `checkd(hits[0] > 0 && hits[1] > 0 && hits[2] > 0, 1'b1);

    // One variable of a call free, the other one given
    offset = 64'h1234_5678_9abc_def0;
    for (int n = 0; n < 4; ++n) begin
      none = free;
      ok = std::randomize(free, tied) with {tied == offset;};
      `checkd(ok, 1);
      `checkd(tied, offset);
      `checkd(free != none, 1'b1);
      offset = ~offset + 64'(n);
    end

    // The ends of the type, and both sides of zero
    draw_all(64'sh8000_0000_0000_0000, 64'sh8000_0000_0000_0002);
    draw_all(64'sh7fff_ffff_ffff_fffc, 64'sh7fff_ffff_ffff_ffff);
    draw_all(-6, -2);
    draw_all(-3, 4);
    draw_all(64'sh7fff_ffff_ffff_ffff, 64'sh7fff_ffff_ffff_ffff);
    draw_none(5, 4);
    draw_none(64'sh7fff_ffff_ffff_ffff, 64'sh8000_0000_0000_0000);

    // All 2**64 values
    none = 0;
    repeat (20) begin
      ok = std::randomize(whole) with {whole inside {[64'd0 : 64'hffff_ffff_ffff_ffff]};};
      `checkd(ok, 1);
      none |= whole;
    end
    `checkd(none[63:60] != 0 && none[3:0] != 0, 1'b1);

    // With a weight per value their number is needed, which has 65 bits
    whole = 64'd42;
    ok = std::randomize(whole) with {
      whole dist {
        [64'd0 : 64'hffff_ffff_ffff_ffff] := 1,
        64'd5 := 1
      };
    };
    `checkd(ok, 0);
    `checkd(whole, 64'd42);

    // The second item weighs 2 * 2**63, the first one nothing, which is known only when run
    offset = 0;
    repeat (50) begin
      ok = std::randomize(whole) with {
        whole dist {
          64'd3 := offset,
          [64'h8000_0000_0000_0000 : 64'hffff_ffff_ffff_ffff] := 2
        };
      };
      `checkd(ok, 1);
      `checkd(whole[63], 1'b1);
    end

    // The two legal values of the wide item share its weight
    obj3 = new;
    hits = '{0, 0, 0, 0, 0};
    repeat (N) begin
      ok = obj3.randomize();
      `checkd(ok, 1);
      `checkd(obj3.z, 64'd99);
      `checkd(obj3.y inside {64'd0, 64'd6, 64'h8000_0000_0000_0000}, 1'b1);
      ++hits[obj3.y == 0 ? 0 : obj3.y == 6 ? 1 : 2];
    end
    `check_near(hits[0], N / 9);
    `check_near(hits[1], 4 * N / 9);
    `check_near(hits[2], 4 * N / 9);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// The ends of a value fixed, what lies between them weighted
class Cls4 #(bit [13:0] PART1 = 0, bit [6:0] PART2 = 0);
  rand bit [63:0] d;
  constraint c_ends {
    d[6:0] == PART2;
    d[63:50] == PART1;
  }
  constraint c_middle {
    soft d[49:7] dist {
      [43'd900 : 43'd999] := 1,
      43'd5 := 200,
      [43'h400_0000_0000 : 43'h7ff_ffff_ffff] :/ 100
    };
  }
endclass

// As before, but bits 7 to 9 are in no constraint
class Cls5;
  rand bit [63:0] d;
  constraint c_ends {
    d[6:0] == 7'd9;
    d[63:50] == 14'd3;
  }
  constraint c_middle {
    soft d[49:10] dist {
      40'd5 := 1,
      40'd6 := 1
    };
  }
endclass

module t_slice;
  localparam int N = 6000;
  localparam bit [13:0] PART1 = 14'h2a05;
  localparam bit [6:0] PART2 = 7'h53;

  int ok;
  int hits[4];

  function automatic void count(bit [42:0] middle);
    if (middle == 5) ++hits[0];
    else if (middle inside {[43'd900 : 43'd999]}) ++hits[1];
    else if (middle[42]) ++hits[2];
    else ++hits[3];
  endfunction

  initial begin
    Cls4 plain;
    Cls4 #(PART1, PART2) obj4;
    Cls5 obj5;
    bit [63:0] prev;

    plain = new;
    hits = '{0, 0, 0, 0};
    for (int n = 0; n < N; ++n) begin
      plain.d = n % 2 == 0 ? '1 : 64'(n);
      ok = plain.randomize();
      `checkd(ok, 1);
      `checkd(plain.d[63:50], 14'd0);
      `checkd(plain.d[6:0], 7'd0);
      count(plain.d[49:7]);
    end
    `check_near(hits[0], N / 2);
    `check_near(hits[1], N / 4);
    `check_near(hits[2], N / 4);
    `checkd(hits[3], 0);

    // One legal value of each item, which has the weight of all of it
    obj4 = new;
    hits = '{0, 0, 0, 0};
    repeat (N) begin
      ok = obj4.randomize() with {d[49:7] inside {43'd5, 43'd950, 43'h600_0000_0001};};
      count(obj4.d[49:7]);
      `checkd(obj4.d[49:7] inside {43'd5, 43'd950, 43'h600_0000_0001}, 1'b1);
      `checkd({obj4.d[63:50], obj4.d[6:0]}, {PART1, PART2});
      `checkd(ok, 1);
    end
    `check_near(hits[0], N / 2);
    `check_near(hits[1], N / 4);
    `check_near(hits[2], N / 4);

    // The soft constraint of the call comes before that of the class
    repeat (20) begin
      ok = obj4.randomize() with {soft d[49:7] == 43'd77;};
      `checkd(ok, 1);
      `checkd(obj4.d, {PART1, 43'd77, PART2});
    end

    // Against a fixed end
    prev = obj4.d;
    ok = obj4.randomize() with {d[6:0] == ~PART2;};
    `checkd(ok, 0);
    `checkd(obj4.d, prev);

    // No weights
    obj4.c_middle.constraint_mode(0);
    hits = '{0, 0, 0, 0};
    repeat (50) begin
      ok = obj4.randomize();
      `checkd(ok, 1);
      `checkd(obj4.d[63:50], PART1);
      `checkd(obj4.d[6:0], PART2);
      count(obj4.d[49:7]);
    end
    `checkd(hits[2] > 0 && hits[3] > 0, 1'b1);

    // Bits that may have any value aren't 0, but left to the solver
    obj5 = new;
    obj5.d = 64'h0123_4567_89ab_cdef;
    ok = obj5.randomize();
    `checkd(ok, 0);
    `checkd(obj5.d, 64'h0123_4567_89ab_cdef);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// The warnings name the constraints as written
module t_fast_diag;
  int amount = 17;
  int bits = 32;
  int ok;

  initial begin
    Cls4 #(14'd1, 7'd2) obj4;
    obj4 = new;
    obj4.d = 64'd3;

    // The shift gives 0, so the upper bound is -1
    ok = std::randomize(amount) with {
      amount >= 0;
      amount <= (1 << bits) - 1;
    };
    `checkd(ok, 0);
    `checkd(amount, 17);

    ok = obj4.randomize() with {d[63:50] == 14'd4;};
    `checkd(ok, 0);
    `checkd(obj4.d, 64'd3);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
