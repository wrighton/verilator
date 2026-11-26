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

module t;
  // Quotient rounded down, unlike '/', to compare with '>>>'
  function automatic int floor_div(int a, int b);
    return a >= 0 ? a / b : -((b - 1 - a) / b);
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
    repeat (100) begin
      randomize_result = macro_items.randomize();
      `checkd(randomize_result, 1);
      got = int'(macro_items.span);
      allowed = got == 11 || (got >= -36 && got <= -18) || (got >= 225 && got <= 261);
      `checkd(allowed, 1'b1);
      ++seen[got == 11 ? 0 : got < 0 ? 1 : 2];
    end
    foreach (seen[i]) `checkd(seen[i] > 0, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
