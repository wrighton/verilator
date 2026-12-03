// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A 'disable soft' under a guard reading random variables applies in the solutions where the
// guard holds, the guard being decided as without the directive (IEEE 1800-2023 18.5.13.2):
// not by the values the variables had before randomize().

class Elem;
  rand bit [7:0] x;
endclass

class Scalar;
  rand bit [7:0] x, y;
  rand bit en;
  constraint c_soft { soft x == 3; soft y == 5; }
  constraint c_dis { if (en) disable soft x; }
endclass

class Hard;
  rand bit [7:0] x;
  rand bit en;
  constraint c_soft { soft x == 3; }
  constraint c_dis { en -> disable soft x; }
  constraint c_en { en == 0; }
endclass

class Member;
  rand Elem a[3];
  rand bit en[3];
  constraint c_soft { foreach (a[i]) soft a[i].x == 8'(20 + i); }
  constraint c_dis { foreach (a[i]) if (en[i]) disable soft a[i].x; }
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class Base;
  rand bit [7:0] x;
  rand bit en;
  constraint c_soft { soft x == 3; }
endclass

class Derived extends Base;
  constraint c_dis { if (en) disable soft x; }
endclass

// A soft constraint after the directive is kept
class Later;
  rand bit [7:0] x;
  rand bit en;
  constraint c_soft { soft x == 3; }
  constraint c_dis { if (en) disable soft x; }
  constraint c_later { soft x == 7; }
endclass

// The guard reads the variable: without the directive, x == 3, so the guard never holds
class SelfGuard;
  rand bit [7:0] x;
  constraint c_soft { soft x == 3; }
  constraint c_dis { if (x > 5) disable soft x; }
endclass

class RandC;
  randc bit [1:0] r;
  rand bit [7:0] x;
  rand bit en;
  constraint c_soft { soft x == 3; }
  constraint c_dis { if (en) disable soft x; }
endclass

// A null receiver its state operand masks is not read (IEEE 1800-2023 18.5.12)
class Masked;
  Elem h;
  bit off;
  rand bit [7:0] x;
  rand bit [6:0] r;
  constraint c_soft { soft x == 3; }
  constraint c_dis { if (r != 0 || (h.x == 1 && off)) disable soft x; }
endclass

module t;
  initial begin
    automatic Scalar s = new;
    automatic Hard h = new;
    automatic Member m = new;
    automatic Base b = new;
    automatic Derived d = new;
    automatic Later l = new;
    automatic SelfGuard g = new;
    automatic RandC rc = new;
    automatic Masked mk = new;
    int ok;
    int ones;
    int kept;
    bit [3:0] seen;

    repeat (20) begin
      // Kept where the guard is false, whatever its value before
      s.en = 1;
      ok = s.randomize() with { en == 0; };
      `checkd(ok, 1);
      `checkd(s.x, 3);
      `checkd(s.y, 5);
      ok = s.randomize() with { en == 1; };
      `checkd(ok, 1);
      `checkd(s.y, 5);
      h.en = 1;
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.x, 3);
    end

    // The guard is drawn as without the directive; dropped where it holds
    ones = 0;
    kept = 0;
    repeat (400) begin
      ok = s.randomize();
      `checkd(ok, 1);
      `checkd(s.y, 5);
      if (s.en) begin
        ++ones;
        if (s.x == 3) ++kept;
      end else begin
        `checkd(s.x, 3);
      end
    end
    `checkd(ones > 120 && ones < 280, 1);
    `checkd(kept < ones / 4, 1);

    ones = 0;
    kept = 0;
    repeat (200) begin
      ok = m.randomize();
      `checkd(ok, 1);
      foreach (m.a[i]) begin
        if (m.en[i]) begin
          ++ones;
          if (m.a[i].x == 8'(20 + i)) ++kept;
        end else begin
          `checkd(m.a[i].x, 8'(20 + i));
        end
      end
    end
    `checkd(ones > 150 && ones < 450, 1);
    `checkd(kept < ones / 4, 1);

    ones = 0;
    repeat (200) begin
      ok = b.randomize() with { if (en) disable soft x; };
      `checkd(ok, 1);
      if (b.en) ++ones;
      else `checkd(b.x, 3);
      ok = d.randomize();
      `checkd(ok, 1);
      if (!d.en) `checkd(d.x, 3);
      ok = l.randomize();
      `checkd(ok, 1);
      `checkd(l.x, 7);
    end
    `checkd(ones > 50 && ones < 150, 1);

    repeat (20) begin
      ok = g.randomize();
      `checkd(ok, 1);
      `checkd(g.x, 3);
    end

    // One randc value per call
    for (int i = 0; i < 40; ++i) begin
      if (i % 4 == 0) seen = '0;
      ok = rc.randomize();
      `checkd(ok, 1);
      `checkd(seen[rc.r], 1'b0);
      seen[rc.r] = 1'b1;
      if (!rc.en) `checkd(rc.x, 3);
    end

    repeat (20) begin
      ok = mk.randomize() with { r == 0; };
      `checkd(ok, 1);
      `checkd(mk.x, 3);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
