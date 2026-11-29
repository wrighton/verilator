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

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
