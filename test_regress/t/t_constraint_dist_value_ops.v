// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(o, lo, hi) begin repeat (8) begin randomize_result = o.randomize(); `checkd(randomize_result, 1); `checkd(o.x inside {[lo : hi]}, 1'b1); end end
`define STEP(n) (((n) + 5) * 9)
// verilog_format: on

// Dist values and range bounds whose outermost operation width replaces, as with its signed
// or real operation, of constant and of state operands

// The operands are narrower than the value, wider, signed, or real
// verilator lint_off WIDTH
// verilator lint_off REALCVT
class PowValue;
  rand bit [63:0] x;
  constraint c {x dist {2 ** 8 := 1};}
endclass

class PowEach;
  rand bit [63:0] x;
  constraint c {x dist {2 ** 8 :/ 1};}
endclass

class ParamOps;
  localparam int P = 128;
  localparam int E = 8;
  localparam int MAX = 64;
  rand bit [63:0] x;
  rand bit [63:0] y;
  rand bit [63:0] z;
  constraint c {
    x dist {P * 2 := 1};
    y dist {2 ** E := 1};
    z dist {[MAX / 2 : MAX] := 1};
  }
endclass

class ConstOps;
  rand bit [63:0] x;
  rand bit [63:0] y;
  rand bit [63:0] z;
  rand bit [63:0] w;
  constraint c {
    x dist {16 * 16 := 1};
    y dist {512 / 2 := 1};
    z dist {1280 % 1024 := 1};
    w dist {512 >>> 1 := 1};
  }
endclass

class PowRange;
  rand bit [39:0] big;
  constraint c_big {
    big dist {
      5 ** 6 := 2,
      [5 ** 4 : 700] :/ 1,
      [3000 : 5 ** 5] :/ 2
    };
  }
endclass

class Remainders;
  int total;
  int parts;
  int below;
  rand bit signed [21:0] pick;
  rand bit signed [21:0] exact;
  constraint c_pick {
    pick dist {
      [below / parts : below >>> 3] :/ 3,
      total % parts := 2,
      [total * parts : 2000] :/ 2
    };
  }
  constraint c_exact {
    exact dist {
      total % parts := 1
    };
  }
endclass

class CondItems;
  bit [1:0] kind;
  int root = 6;
  rand bit [17:0] level;
  constraint c_level {
    if (kind == 2'd3) {
      level == 18'd77;
    } else {
      (kind != 2'd0) ->
      level dist {
        root * 40 := 1,
        [root ** 2 : 50] :/ 1
      };
      (kind == 2'd0) -> level > 18'd1000;
    }
  }
endclass

class RealItems;
  real top = 96.5;
  rand bit [10:0] whole;
  constraint c_whole {
    whole dist {
      [9 * 10 : top - 0.5] :/ 3,
      11'd7 := 1
    };
  }
endclass

// Operands behind handles, and items of a queue
class Stage;
  int mul;
  Stage nxt;
endclass

class HandleItems;
  Stage first;
  int marks[$];
  rand bit [44:0] far;
  rand bit [44:0] near;
  constraint c_far {
    far dist {
      [marks[1] % 10 : marks[1] / 10] :/ 2,
      first.nxt.mul * 1000 := 3
    };
  }
  constraint c_near {near dist {marks[$] ** 2 := 5};}
endclass

// Both ends from a macro
class MacroItems;
  rand bit signed [28:0] span;
  constraint c_span {
    span dist {
      29'sd11 :/ 1,
      [`STEP(-9) : `STEP(-7)] :/ 4,
      [`STEP(20) : `STEP(24)] := 1
    };
  }
endclass

// verilator lint_on REALCVT
// verilator lint_on WIDTH

// Each value and bound compared with the expression in the larger width of the two
// verilator lint_off WIDTH
class WideValues;
  bit [7:0] a = 200;
  bit [7:0] b = 100;
  rand bit [15:0] x;
  rand bit [15:0] y;
  rand bit [15:0] z;
  constraint c {
    x dist {a + b := 1};
    y dist {8'd200 + 8'd100 := 1};
    z dist {'1 := 1};
  }
endclass

class LeftOps;
  rand bit [7:0] p;
  rand bit [7:0] q;
  rand bit [7:0] m;
  constraint c_pq {(p + q) dist {300 := 1, [400 : 410] := 1};}
  // 8 bits of m + 10 would accept m from 247 up
  constraint c_m {(m + 8'd10) dist {[1 : 15] := 1};}
endclass

class PartRange;
  bit [7:0] a = 200;
  rand bit [7:0] u;
  // [250 : 260]
  constraint c {u dist {[250 : a + 60] := 1, 5 := 4};}
endclass

class Unreached;
  bit [7:0] a = 200;
  bit [15:0] b = 100;
  rand bit [7:0] k;
  // 300 := 2
  constraint c {k dist {a + b := 2, 7 := 1, 9 := 3};}
endclass

class Shifts;
  bit [7:0] a = 200;
  bit [7:0] b = 100;
  bit [7:0] f = 5;
  rand bit [15:0] s1;
  rand bit [15:0] s2;
  rand bit [7:0] n1;
  rand bit [7:0] n2;
  constraint c {
    s1 dist {(a + b) >> 1 := 1};
    s2 dist {(a * f) >> 2 := 1};
    n1 dist {(a + b) >> 1 := 1};
    n2 dist {(a * f) >> 2 := 1};
  }
endclass
// verilator lint_on WIDTH

module t;
  // Quotient rounded down, unlike '/', to compare with '>>>'
  function automatic int floor_div(int a, int b);
    return a >= 0 ? a / b : -((b - 1 - a) / b);
  endfunction

  // What each dist allows, computed in 32 bits
  function automatic bit left_ok(int p, int q);
    return p + q == 300 || (p + q >= 400 && p + q <= 410);
  endfunction
  function automatic bit m_ok(int m);
    return m + 10 >= 1 && m + 10 <= 15;
  endfunction
  function automatic bit part_ok(int u);
    return u == 5 || (u >= 250 && u <= 260);
  endfunction
  function automatic bit unreached_ok(int k);
    return k == 300 || k == 7 || k == 9;
  endfunction

  // Chi-square of two counts against shares w0 : w1, 1 degree of freedom;
  // a correct draw exceeds 24.0 with probability about 1e-6
  function automatic real chi2(int c0, int c1, real w0, real w1);
    real e0 = (c0 + c1) * w0 / (w0 + w1);
    real e1 = (c0 + c1) * w1 / (w0 + w1);
    return (c0 - e0) * (c0 - e0) / e0 + (c1 - e1) * (c1 - e1) / e1;
  endfunction

  initial begin
    int randomize_result;
    PowRange five;
    Remainders rem;
    CondItems cond_items;
    RealItems real_items;
    HandleItems handle_items;
    MacroItems macro_items;
    int seen[3];
    int got;
    bit allowed;
    PowValue pv;
    PowEach pe;
    ParamOps po;
    ConstOps co;
    WideValues wide;
    LeftOps left;
    PartRange part;
    Unreached unreached;
    Shifts shifts;

    pv = new;
    repeat (4) begin
      randomize_result = pv.randomize();
      `checkd(randomize_result, 1);
      `checkd(pv.x, 256);
    end
    pe = new;
    randomize_result = pe.randomize();
    `checkd(randomize_result, 1);
    `checkd(pe.x, 256);

    po = new;
    randomize_result = po.randomize();
    `checkd(randomize_result, 1);
    `checkd(po.x, 256);
    `checkd(po.y, 256);
    `checkd(po.z inside {[32 : 64]}, 1'b1);

    co = new;
    randomize_result = co.randomize();
    `checkd(randomize_result, 1);
    `checkd(co.x, 256);
    `checkd(co.y, 256);
    `checkd(co.z, 256);
    `checkd(co.w, 256);

    five = new;
    seen = '{0, 0, 0};
    repeat (64) begin
      randomize_result = five.randomize();
      `checkd(randomize_result, 1);
      got = int'(five.big);
      `checkd(got inside {15625, [625 : 700], [3000 : 3125]}, 1'b1);
      ++seen[got > 5000 ? 0 : got < 1000 ? 1 : 2];
    end
    foreach (seen[i]) `checkd(seen[i] > 0, 1);

    // The operands change between the calls
    rem = new;
    for (int n = 0; n < 4; ++n) begin
      rem.total = 91 + 100 * n;
      rem.parts = 4 + n % 2;
      rem.below = -37 - 11 * n;
      seen = '{0, 0, 0};
      repeat (48) begin
        automatic int rest = rem.total;
        while (rest >= rem.parts) rest -= rem.parts;
        randomize_result = rem.randomize();
        `checkd(randomize_result, 1);
        got = int'(rem.exact);
        `checkd(got, rest);
        got = int'(rem.pick);
        `checkd(got inside {rest,
                            [-((-rem.below) / rem.parts) : floor_div(rem.below, 8)],
                            [rem.total * rem.parts : 2000]}, 1'b1);
        ++seen[got < 0 ? 0 : got == rest ? 1 : 2];
      end
      foreach (seen[i]) `checkd(seen[i] > 0, 1);
    end

    cond_items = new;
    for (int k = 0; k < 4; ++k) begin
      cond_items.kind = 2'(k);
      cond_items.root = 6 + k % 2;
      seen = '{0, 0, 0};
      repeat (32) begin
        randomize_result = cond_items.randomize();
        `checkd(randomize_result, 1);
        got = int'(cond_items.level);
        case (k)
          0: allowed = got > 1000;
          1: allowed = got inside {280, 49, 50};
          2: allowed = got inside {240, [36 : 50]};
          default: allowed = got == 77;
        endcase
        `checkd(allowed, 1'b1);
        ++seen[got inside {240, 280} ? 0 : got <= 50 ? 1 : 2];
      end
      // Both items if the dist applies, neither if not
      `checkd(seen[0] > 0, k == 1 || k == 2);
      `checkd(seen[1] > 0, k == 1 || k == 2);
    end

    real_items = new;
    for (int n = 0; n < 3; ++n) begin
      real_items.top = 96.5 + 20.0 * n;
      seen = '{0, 0, 0};
      repeat (40) begin
        randomize_result = real_items.randomize();
        `checkd(randomize_result, 1);
        got = int'(real_items.whole);
        `checkd(got inside {7, [90 : 96 + 20 * n]}, 1'b1);
        ++seen[got == 7 ? 0 : 1];
      end
      `checkd(seen[0] > 0, 1);
      `checkd(seen[1] > 0, 1);
    end

    handle_items = new;
    handle_items.first = new;
    handle_items.first.nxt = new;
    for (int n = 1; n < 4; ++n) begin
      handle_items.first.mul = -1;
      handle_items.first.nxt.mul = 7 * n;
      handle_items.marks = '{0, 126 + 100 * n, 80 + n};
      seen = '{0, 0, 0};
      repeat (40) begin
        randomize_result = handle_items.randomize();
        `checkd(randomize_result, 1);
        `checkd(handle_items.near, 6400 + 160 * n + n * n);
        got = int'(handle_items.far);
        `checkd(got == 7000 * n || (got >= 6 && got <= 12 + 10 * n), 1'b1);
        ++seen[got == 7000 * n ? 0 : 1];
      end
      `checkd(seen[0] > 0, 1);
      `checkd(seen[1] > 0, 1);
    end

    macro_items = new;
    seen = '{0, 0, 0};
    repeat (400) begin
      randomize_result = macro_items.randomize();
      `checkd(randomize_result, 1);
      got = int'(macro_items.span);
      allowed = got == 11 || (got >= -36 && got <= -18) || (got >= 225 && got <= 261);
      `checkd(allowed, 1'b1);
      ++seen[got == 11 ? 0 : got < 0 ? 1 : 2];
    end
    foreach (seen[i]) `checkd(seen[i] > 0, 1);

    // A value that is an operation, wider in the comparison than in itself; a fill literal
    wide = new;
    randomize_result = wide.randomize();
    `checkd(randomize_result, 1);
    `checkd(wide.x, 300);
    `checkd(wide.y, 300);
    `checkd(wide.z, 16'hffff);

    // An operation on the left side, against wider values
    left = new;
    repeat (32) begin
      randomize_result = left.randomize();
      `checkd(randomize_result, 1);
      `checkd(left_ok(int'(left.p), int'(left.q)), 1'b1);
      `checkd(m_ok(int'(left.m)), 1'b1);
    end

    // A := range reached only in part: 6 of its 11 values; all 11 weigh, 11 : 4
    part = new;
    seen = '{0, 0, 0};
    repeat (1500) begin
      randomize_result = part.randomize();
      `checkd(randomize_result, 1);
      `checkd(part_ok(int'(part.u)), 1'b1);
      ++seen[part.u == 5 ? 1 : 0];
    end
    if (chi2(seen[0], seen[1], 11, 4) > 24.0) begin
      $write("%%Error: range %0d, 5 %0d\n", seen[0], seen[1]);
      `stop;
    end

    // An item no value reaches keeps its weight; the others share as 1 : 3
    unreached = new;
    seen = '{0, 0, 0};
    repeat (800) begin
      randomize_result = unreached.randomize();
      `checkd(randomize_result, 1);
      `checkd(unreached_ok(int'(unreached.k)), 1'b1);
      ++seen[unreached.k == 7 ? 0 : 1];
    end
    if (chi2(seen[0], seen[1], 1, 3) > 24.0) begin
      $write("%%Error: 7 %0d, 9 %0d\n", seen[0], seen[1]);
      `stop;
    end

    // A shift of a sum and of a product: wraps only in the narrower comparison
    shifts = new;
    randomize_result = shifts.randomize();
    `checkd(randomize_result, 1);
    `checkd(shifts.s1, (200 + 100) >> 1);
    `checkd(shifts.s2, (200 * 5) >> 2);
    `checkd(int'(shifts.n1), ((200 + 100) % 256) >> 1);
    `checkd(int'(shifts.n2), ((200 * 5) % 256) >> 2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
