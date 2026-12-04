// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Objects seeded alike pick the same dist values, whatever other random
// calls happen in between (IEEE 1800-2023 18.14).

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

class Dist;
  rand bit [14:0] x;
  rand bit [6:0] y;
  constraint c_x {x dist {0 := 1, [1 : 15'h7ffe] :/ 3, 15'h7fff := 1};}
  constraint c_y {y dist {[3 : 9] := 1, 7'h40 :/ 2};}
endclass

class DistChild extends Dist;
  rand bit [4:0] z;
  constraint c_z {z dist {[1 : 30] :/ 1, 31 := 1};}
endclass

class DistArr;
  rand bit [9:0] q[$];
  constraint c_size {q.size() == 5;}
  constraint c_q {foreach (q[i]) q[i] dist {[2 : 1000] :/ 1, 1 := 1};}
endclass

module t;
  initial begin
    begin
      Dist d1;
      Dist d2;
      int ok1, ok2;
      int nvaried;
      bit [14:0] prev;
      d1 = new;
      d2 = new;
      nvaried = 0;
      prev = 0;
      d1.srandom(11);
      d2.srandom(11);
      repeat (40) begin
        ok1 = d1.randomize();
        void'($urandom);
        ok2 = d2.randomize();
        `checkd(ok1, 1);
        `checkd(ok2, 1);
        `checkd(d1.x, d2.x);
        `checkd(d1.y, d2.y);
        if (d1.x != prev) ++nvaried;
        prev = d1.x;
      end
      if (nvaried < 20) `stop;
    end

    begin
      DistChild c1;
      DistChild c2;
      int ok1, ok2;
      c1 = new;
      c2 = new;
      c1.srandom(5);
      c2.srandom(5);
      repeat (40) begin
        ok1 = c1.randomize();
        ok2 = c2.randomize();
        `checkd(ok1, 1);
        `checkd(ok2, 1);
        `checkd(c1.x, c2.x);
        `checkd(c1.y, c2.y);
        `checkd(c1.z, c2.z);
      end
    end

    begin
      DistArr a1;
      DistArr a2;
      int ok1, ok2;
      a1 = new;
      a2 = new;
      a1.srandom(7);
      a2.srandom(7);
      repeat (20) begin
        ok1 = a1.randomize();
        ok2 = a2.randomize();
        `checkd(ok1, 1);
        `checkd(ok2, 1);
        `checkd(a1.q.size(), 5);
        `checkd(a2.q.size(), 5);
        foreach (a1.q[i]) `checkd(a1.q[i], a2.q[i]);
      end
    end

    begin
      Dist d;
      string state;
      bit [14:0] xs[$];
      bit [6:0] ys[$];
      int ok;
      d = new;
      state = d.get_randstate();
      repeat (20) begin
        ok = d.randomize();
        `checkd(ok, 1);
        xs.push_back(d.x);
        ys.push_back(d.y);
      end
      d.set_randstate(state);
      foreach (xs[i]) begin
        void'($urandom);
        ok = d.randomize();
        `checkd(ok, 1);
        `checkd(d.x, xs[i]);
        `checkd(d.y, ys[i]);
      end
    end

    begin
      Dist d;
      int ok;
      int nzero;
      int nhigh;
      d = new;
      nzero = 0;
      nhigh = 0;
      repeat (1000) begin
        ok = d.randomize();
        `checkd(ok, 1);
        if (d.x == 0) ++nzero;
        if (d.y == 7'h40) ++nhigh;
      end
      // Expected 200 zeros and about 222 picks of the single value
      if (nzero < 120 || nzero > 280) `stop;
      if (nhigh < 140 || nhigh > 310) `stop;
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
