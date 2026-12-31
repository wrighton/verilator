// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Packet;
  rand int x;
  rand int y;
  rand int z;
  rand int w;
  rand int v;
  rand int u;
  rand bit [31:0] b;
  rand bit [31:0] c;
  rand bit [31:0] d;
  rand bit [31:0] e;
  rand bit [31:0] f;
  rand bit tiny;
  rand bit zero;
  rand bit one;
  rand int out0, out1, out2, out3, out4, out5, out6;

  bit state;

  typedef bit signed [63:0] s64;
  typedef bit [63:0] u64;

  constraint arith { x + x - x == x; }
  constraint divmod { int'((x % 5) / 2) != (b % 99) / 7; }
  constraint mul { x * 9 != b * 3; }
  constraint mul_signed {
    y * y == 4;
    y > 0;
    y < 4;
    z * z == 4;
    z < 0;
    z > -4;
  }
  constraint c_power { e ** 32'h5 < 10000; }
  constraint c_power_ss { w ** 5 < 10000; }
  constraint c_power_us { f ** 5 < 10000; }
  constraint c_power_su { v ** 32'h5 < 10000; }
  constraint c_power_many { u ** 2 ** 3 < 1000; u > 2; u < 10; }
  // check for negative values in constant
  constraint c_power_neg_exp { v ** 4'shf == 0; }
  constraint c_power_u_neg_exp { f ** 4'shf == 0; }
  constraint c_power_zero_exp { v ** 0 == 1; }
  constraint c_power_u_zero_exp { f ** 0 == 1; }
  constraint impl { tiny == 1 -> x != 10; }
  constraint concat { {c, b} != 'h1111; }
  constraint unary { !(-~c == 'h22); }
  constraint log { ((b ^ c) & (b >>> c | b >> c | b << c)) > 0; }
  constraint cmps { x < x || x <= x || x > x || x >= x; }
  constraint cmpu { b < b || b <= b || b > b || b >= b; }
  constraint ext { s64'(x) != u64'(tiny); }
  constraint cond { (tiny == 1 ? b : c) != 17; }
  constraint zero_c { zero == 0; }
  constraint one_c { one == 1; }
  constraint sel { d[15:8] == 8'h55; }
  constraint ifelse {
    if (one) out0 == 'h333;

    if (!one) tiny != tiny;
    else out1 == 'h333;
    if (one == 1) out2 == 'h333;
    else tiny != tiny;
    if (0) tiny != tiny;
    else out3 == 'h333;
    if (1) out4 == 'h333;
    else tiny != tiny;

    if (one == 1)
      if (1) { out5 == 'h333; out5 == 'h333; out5 == 'h333; }
      else tiny != tiny;
    else
      if (1) tiny != tiny;
      else { tiny != tiny; }

    if (1)
      if (one == 1) { out6 == 'h333; out6 == 'h333; out6 == 'h333; }
      else tiny != tiny;
    else
      if (one == 1) tiny != tiny;
      else { tiny != tiny; }

    if (one && zero) tiny != tiny;
    if (~one && zero) tiny != tiny;
    if (zero || (one & zero)) tiny != tiny;
    if (zero && (one | zero)) tiny != tiny;
  }

endclass

// The result of % takes the sign of the first operand (IEEE 1800-2023 11.4.3).
class SignedMod;
  rand bit signed [6:0] a7;
  rand bit signed [6:0] b7;
  rand bit signed [6:0] r7;
  rand bit signed [32:0] a33;
  rand bit signed [32:0] b33;
  rand bit signed [32:0] r33;
  rand bit signed [64:0] a65;
  rand bit signed [64:0] b65;
  rand bit signed [64:0] r65;
  constraint c { r7 == a7 % b7; r33 == a33 % b33; r65 == a65 % b65; }
endclass

// Negative constant exponents: IEEE 1800-2023 Table 11-4, where x is 0 in 2 states. An unsigned
// context makes the base unsigned, not the exponent.
class NegativePower;
  int base = -7;
  int zero = 0;
  int minus_one = -1;
  bit [6:0] base7 = 5;
  rand bit [31:0] eq, in, zero_u, big_exp;
  rand int zero_s, odd, even;
  rand int rand_base[4];
  rand int rand_odd[4], rand_even[4];
  rand bit [31:0] rand_u[4];
  constraint c_unsigned {
    eq == base ** 4'shf;
    in inside {[base ** 3'sb110 : base ** 4'shf]};
    zero_u == zero ** 4'shf;
  }
  constraint c_signed {
    zero_s == zero ** 4'shf;
    odd == minus_one ** 4'shf;
    even == minus_one ** 3'sb110;
    // An unsigned exponent is never negative
    big_exp == 32'(base7) ** 32'hffff_ffff;
  }
  constraint c_rand {
    rand_base[0] == -1;
    rand_base[1] == 0;
    rand_base[2] == 1;
    rand_base[3] == 7;
    foreach (rand_base[i]) {
      rand_odd[i] == rand_base[i] ** 4'shf;
      rand_even[i] == rand_base[i] ** 3'sb110;
      rand_u[i] == rand_base[i] ** 4'shf;
    }
  }
endclass

// An unsigned operand makes a power unsigned also in a signed context
class UnsignedPower;
  bit [3:0] u = 4'd15;
  bit signed [3:0] s = -4'sd1;
  bit [30:0] u31 = 31'd3;
  rand bit signed [9:0] eq, in, range;
  rand bit signed [32:0] in33;
  rand bit signed [62:0] dst63;
  constraint c {
    eq == (s * u) ** 2;
    in inside {(s * u) ** 2};
    range inside {[(s * u) ** 2 : (s * u) ** 2]};
    in33 inside {(s * u31) ** 2};
    dst63 dist {(s * u31) ** 2 := 1};
  }
endclass

// Only -7 and -3 in range leave a remainder of -3 by 4.
class SignedModOperand;
  rand bit signed [32:0] a;
  constraint c { a inside {[-10:10]}; a % 4 == -3; }
endclass

module t;

  Packet p;

  int v;

  initial begin
    automatic SignedMod m = new;
    automatic int ok;
    for (int k = 0; k < 4; k++) begin
      automatic int a = (k % 2 == 0) ? -7 : 7;
      automatic int b = (k < 2) ? 4 : -4;
      ok = m.randomize() with {
        a7 == 7'(a); b7 == 7'(b); a33 == 33'(a); b33 == 33'(b); a65 == 65'(a); b65 == 65'(b);
      };
      `checkd(ok, 1);
      `checkd(m.r7, m.a7 % m.b7);
      `checkd(m.r33, m.a33 % m.b33);
      `checkd(m.r65, m.a65 % m.b65);
    end
  end

  initial begin
    automatic NegativePower p = new;
    automatic int ok;
    ok = p.randomize();
    `checkd(ok, 1);
    `checkd(p.eq, 0);
    `checkd(p.in, 0);
    `checkd(p.zero_u, 0);
    `checkd(p.zero_s, 0);
    `checkd(p.odd, -1);
    `checkd(p.even, 1);
    `checkh(p.big_exp, 32'hcccccccd);
    foreach (p.rand_base[i]) begin
      `checkd(p.rand_odd[i], i == 0 ? -1 : i == 2 ? 1 : 0);
      `checkd(p.rand_even[i], i == 0 || i == 2 ? 1 : 0);
      `checkd(p.rand_u[i], i == 2 ? 1 : 0);
    end
  end

  initial begin
    automatic UnsignedPower p = new;
    automatic int ok;
    ok = p.randomize();
    `checkd(ok, 1);
    // 225 ** 2 modulo 1024
    `checkd(p.eq, 449);
    `checkd(p.in, 449);
    `checkd(p.range, 449);
    // The products are 33 and 63 bits wide, unsigned
    `checkd(p.in33, 33'sd2025);
    `checkd(p.dst63, 63'sd2025);
  end

  initial begin
    automatic SignedModOperand m = new;
    automatic int ok;
    repeat (8) begin
      ok = m.randomize();
      `checkd(ok, 1);
      `checkd(m.a % 4, -3);
    end
  end

  initial begin
    p = new;
    v = p.randomize();
    if (v != 1) $stop;
    if ((p.x % 5) / 2 == (p.b % 99) / 7) $stop;
    if (p.x * 9 == p.b * 3) $stop;
    if (p.y != 2) $stop;
    if (p.z != -2) $stop;
    if (p.w ** 5 >= 10000) $stop;
    if (p.e ** 32'h5 >= 10000) $stop;
    if (p.v ** 32'h5 >= 10000) $stop;
    if (p.f ** 5 >= 10000) $stop;
    if (p.u != 3) $stop;
    if (p.tiny && p.x == 10) $stop;
    if ({p.c, p.b} == 'h1111) $stop;
    if (-~p.c == 'h22) $stop;
    if (((p.b ^ p.c) & (p.b >>> p.c | p.b >> p.c | p.b << p.c)) <= 0) $stop;
    if (p.x == int'(p.tiny)) $stop;
    if ((p.tiny == 1 ? p.b : p.c) == 17) $stop;
    if ((p.tiny == 1 ? p.b : p.c) == 17) $stop;
    if (p.zero != 0) $stop;
    if (p.one != 1) $stop;
    if (p.out0 != 'h333) $stop;
    if (p.out1 != 'h333) $stop;
    if (p.out2 != 'h333) $stop;
    if (p.out3 != 'h333) $stop;
    if (p.out4 != 'h333) $stop;
    if (p.out5 != 'h333) $stop;
    if (p.out6 != 'h333) $stop;
    if (p.d[15:8] != 'h55) $stop;

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
