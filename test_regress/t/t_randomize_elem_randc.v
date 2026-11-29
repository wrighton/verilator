// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randc members of the objects of a rand handle array solved by the containing object cycle in
// each object (IEEE 1800-2023 18.4.2); while their rand_mode is off, kept, the cycle paused

class Elem;
  rand bit [7:0] w;
  randc bit [2:0] rc;
endclass

class Holder;
  rand Elem arr[2];
  constraint c {foreach (arr[i]) arr[i].rc != 3'd7;}
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

// Cycles of equal used counts but different lengths: only the exhausted one restarts
class TieHolder;
  rand Elem arr[2];
  constraint c {arr[0].rc != 3'd7;}
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

// A randc cycle in a solve with solve...before restarts in the phased solve
class Phased;
  randc bit [1:0] a;
  rand bit [1:0] b;
  rand bit [1:0] x;
  constraint c {
    solve b before x;
    x != b;
    a != 2'd3;
  }
endclass

// Two cycles over different values exhausting at the same solve: both restart
class TwoDomains;
  randc bit [1:0] a;
  randc bit [1:0] b;
  constraint c {
    a inside {0, 1};
    b inside {2, 3};
  }
endclass

// Cycles of 7, 2 and 5 values
class Domains;
  randc bit [2:0] a;
  randc bit [1:0] b;
  randc bit [3:0] c;
  constraint dom {
    a != 3'd7;
    b inside {[0 : 1]};
    c < 4'd5;
  }
endclass

class PhasedDomains extends Domains;
  rand bit [1:0] p;
  rand bit [1:0] q;
  constraint ph {
    solve p before q;
    q != p;
  }
endclass

class DomainsHolder;
  rand Domains arr[1];
  function new();
    arr[0] = new;
  endfunction
endclass

// Cycles of 7, 4 and 8 values
class SpanHolder;
  rand Elem arr[3];
  constraint c {
    arr[0].rc != 3'd7;
    arr[1].rc < 3'd4;
  }
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

// Cycles the constraint couples, and one independent of them
class Coupled;
  randc bit a;
  randc bit b;
  randc bit c;
  randc bit [2:0] d;
  constraint k {
    {a, b, c} inside {3'b001, 3'b010, 3'b100};
    d != 3'd7;
  }
endclass

// Held objects whose own constraint holds a state value changing at every call
class HeldElem;
  randc bit [2:0] x;
  randc bit [1:0] y;
  rand bit [6:0] v;
  bit [6:0] state_value;
  constraint local_b {
    x inside {[3'd1 : 3'd5]};
    y < 2'd3;
    v != state_value;
  }
endclass

class HeldHolder;
  rand HeldElem a[2];
  constraint h {
    foreach (a[i]) {
      a[i].x <= 3'd5;
      a[i].y != 2'd3;
    }
  }
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Each window of a cycle's length draws no value twice
class CycleCheck;
  int len;
  int count;
  bit [15:0] seen;
  function new(int len);
    this.len = len;
  endfunction
  function void draw(int value);
    if (count % len == 0) seen = 0;
    `checkd(seen[value], 0);
    seen[value] = 1;
    ++count;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    int randomize_result;
    bit [7:0] seen0;
    bit [7:0] seen1;

    // Each cycle of 7 calls draws the 7 legal values of each object once
    repeat (3) begin
      seen0 = 0;
      seen1 = 0;
      repeat (7) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(seen0[h.arr[0].rc], 0);
        `checkd(seen1[h.arr[1].rc], 0);
        seen0[h.arr[0].rc] = 1;
        seen1[h.arr[1].rc] = 1;
      end
    end

    // Off: kept, the other object's cycle goes on
    h.arr[0].rc.rand_mode(0);
    h.arr[0].rc = 3'd3;
    seen1 = 0;
    repeat (7) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.arr[0].rc, 3);
      `checkd(seen1[h.arr[1].rc], 0);
      seen1[h.arr[1].rc] = 1;
    end

    // Back on: a full cycle, not counting the kept values
    h.arr[0].rc.rand_mode(1);
    seen0 = 0;
    repeat (7) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(seen0[h.arr[0].rc], 0);
      seen0[h.arr[0].rc] = 1;
    end

    // A pause of one object out of phase with the other: both cycles go on, each in its phase
    begin
      automatic Holder g = new;
      bit [7:0] seen_g0;
      bit [7:0] seen_g1;
      // 3 calls of both, then 3 calls of arr[1] alone: arr[1] completes its first cycle
      repeat (3) begin
        randomize_result = g.randomize();
        `checkd(randomize_result, 1);
        `checkd(seen_g0[g.arr[0].rc], 0);
        `checkd(seen_g1[g.arr[1].rc], 0);
        seen_g0[g.arr[0].rc] = 1;
        seen_g1[g.arr[1].rc] = 1;
      end
      g.arr[0].rc.rand_mode(0);
      repeat (4) begin
        randomize_result = g.randomize();
        `checkd(randomize_result, 1);
        `checkd(seen_g1[g.arr[1].rc], 0);
        seen_g1[g.arr[1].rc] = 1;
      end
      g.arr[0].rc.rand_mode(1);
      // arr[0] completes its first cycle in 4 calls, while arr[1] starts its second
      seen_g1 = 0;
      repeat (4) begin
        randomize_result = g.randomize();
        `checkd(randomize_result, 1);
        `checkd(seen_g0[g.arr[0].rc], 0);
        `checkd(seen_g1[g.arr[1].rc], 0);
        seen_g0[g.arr[0].rc] = 1;
        seen_g1[g.arr[1].rc] = 1;
      end
      // Then full cycles of each, out of phase by 4 calls
      repeat (2) begin
        seen_g0 = 0;
        repeat (3) begin
          randomize_result = g.randomize();
          `checkd(randomize_result, 1);
          `checkd(seen_g1[g.arr[1].rc], 0);
          seen_g1[g.arr[1].rc] = 1;
          `checkd(seen_g0[g.arr[0].rc], 0);
          seen_g0[g.arr[0].rc] = 1;
        end
        seen_g1 = 0;
        repeat (4) begin
          randomize_result = g.randomize();
          `checkd(randomize_result, 1);
          `checkd(seen_g0[g.arr[0].rc], 0);
          seen_g0[g.arr[0].rc] = 1;
          `checkd(seen_g1[g.arr[1].rc], 0);
          seen_g1[g.arr[1].rc] = 1;
        end
      end
    end

    // arr[0] cycles through 7 values, arr[1] through 8
    begin
      automatic TieHolder th = new;
      bit [7:0] seen_t0;
      bit [7:0] seen_t1;
      for (int k = 0; k < 56; ++k) begin
        if (k % 7 == 0) seen_t0 = 0;
        if (k % 8 == 0) seen_t1 = 0;
        randomize_result = th.randomize();
        `checkd(randomize_result, 1);
        `checkd(seen_t0[th.arr[0].rc], 0);
        `checkd(seen_t1[th.arr[1].rc], 0);
        seen_t0[th.arr[0].rc] = 1;
        seen_t1[th.arr[1].rc] = 1;
      end
    end

    begin
      automatic Phased ph = new;
      bit [3:0] seen_p;
      repeat (3) begin
        seen_p = 0;
        repeat (3) begin
          randomize_result = ph.randomize();
          `checkd(randomize_result, 1);
          `checkd(seen_p[ph.a], 0);
          `checkd(ph.x != ph.b, 1);
          seen_p[ph.a] = 1;
        end
      end
    end

    // A failing call of the phased solve keeps the values
    begin
      automatic Phased pf = new;
      bit [1:0] a0;
      randomize_result = pf.randomize();
      `checkd(randomize_result, 1);
      a0 = pf.a;
      randomize_result = pf.randomize() with {x == b;};
      `checkd(randomize_result, 0);
      `checkd(pf.a, a0);
    end

    begin
      automatic TwoDomains td = new;
      bit [3:0] seen_a;
      bit [3:0] seen_b;
      repeat (4) begin
        seen_a = 0;
        seen_b = 0;
        repeat (2) begin
          randomize_result = td.randomize();
          `checkd(randomize_result, 1);
          `checkd(seen_a[td.a], 0);
          `checkd(seen_b[td.b], 0);
          seen_a[td.a] = 1;
          seen_b[td.b] = 1;
        end
      end
    end

    // Each cycle restarts when its own values are used up, also when another restarts at the
    // same solve
    begin
      automatic DomainsHolder dh = new;
      automatic Domains d = new;
      automatic PhasedDomains pd = new;
      automatic CycleCheck checks[9];
      foreach (checks[i]) checks[i] = new(i % 3 == 0 ? 7 : i % 3 == 1 ? 2 : 5);
      repeat (70) begin
        randomize_result = dh.randomize();
        `checkd(randomize_result, 1);
        randomize_result = d.randomize();
        `checkd(randomize_result, 1);
        randomize_result = pd.randomize();
        `checkd(randomize_result, 1);
        `checkd(pd.q != pd.p, 1);
        checks[0].draw(int'(dh.arr[0].a));
        checks[1].draw(int'(dh.arr[0].b));
        checks[2].draw(int'(dh.arr[0].c));
        checks[3].draw(int'(d.a));
        checks[4].draw(int'(d.b));
        checks[5].draw(int'(d.c));
        checks[6].draw(int'(pd.a));
        checks[7].draw(int'(pd.b));
        checks[8].draw(int'(pd.c));
      end
    end

    // arr[0] and arr[1] exhaust at the same solve, every 28 calls
    begin
      automatic SpanHolder sh = new;
      automatic CycleCheck check0 = new(7);
      automatic CycleCheck check1 = new(4);
      automatic CycleCheck check2 = new(8);
      repeat (112) begin
        randomize_result = sh.randomize();
        `checkd(randomize_result, 1);
        check0.draw(int'(sh.arr[0].rc));
        check1.draw(int'(sh.arr[1].rc));
        check2.draw(int'(sh.arr[2].rc));
      end
    end

    // A cycle of 8 values that drew the same 7 values as an exhausted cycle of 7 goes on
    repeat (32) begin
      TieHolder th;
      CycleCheck check0;
      CycleCheck check1;
      th = new;
      check0 = new(7);
      check1 = new(8);
      repeat (16) begin
        randomize_result = th.randomize();
        `checkd(randomize_result, 1);
        check0.draw(int'(th.arr[0].rc));
        check1.draw(int'(th.arr[1].rc));
      end
    end

    // The independent cycle goes on while the coupled ones restart as the constraint requires
    begin
      automatic Coupled cp = new;
      automatic CycleCheck check_d = new(7);
      repeat (42) begin
        randomize_result = cp.randomize();
        `checkd(randomize_result, 1);
        `checkd(cp.a + cp.b + cp.c, 1);
        check_d.draw(int'(cp.d));
      end
    end

    // A failing randomize(null) draws nothing: the cycles go on
    begin
      automatic Domains d = new;
      automatic CycleCheck check_a = new(7);
      automatic CycleCheck check_b = new(2);
      automatic CycleCheck check_c = new(5);
      bit [2:0] a;
      repeat (35) begin
        randomize_result = d.randomize();
        `checkd(randomize_result, 1);
        check_a.draw(int'(d.a));
        check_b.draw(int'(d.b));
        check_c.draw(int'(d.c));
        a = d.a;
        d.a = 3'd7;
        randomize_result = d.randomize(null);
        `checkd(randomize_result, 0);
        d.a = a;
      end
    end

    // A state value changing at every call in the constraints of held objects changes no
    // constraint on their randc fields: the cycles of x (5 values) and y (3 values) of each go on,
    // steady and with y off at different calls in each object
    for (int toggle = 0; toggle < 2; ++toggle) begin
      automatic HeldHolder hh = new;
      automatic CycleCheck checks[4];
      foreach (checks[i]) checks[i] = new(i % 2 == 0 ? 5 : 3);
      for (int k = 0; k < 63; ++k) begin
        hh.a[0].state_value = 7'(k + 19);
        hh.a[1].state_value = 7'(k + 29);
        if (toggle != 0) begin
          hh.a[0].y.rand_mode(k % 7 < 4 ? 1 : 0);
          hh.a[1].y.rand_mode(k % 9 < 5 ? 1 : 0);
        end
        randomize_result = hh.randomize();
        `checkd(randomize_result, 1);
        checks[0].draw(int'(hh.a[0].x));
        if (hh.a[0].y.rand_mode() != 0) checks[1].draw(int'(hh.a[0].y));
        checks[2].draw(int'(hh.a[1].x));
        if (hh.a[1].y.rand_mode() != 0) checks[3].draw(int'(hh.a[1].y));
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
