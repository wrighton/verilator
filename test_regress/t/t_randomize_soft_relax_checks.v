// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Soft constraints dropped among many compatible ones keep the IEEE 1800-2023
// 18.5.13 priorities, and the solver checks they take stay few (see .py)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Item;
  rand int unsigned x[];
  rand int unsigned dly[];
  rand int unsigned dmax;
  rand bit [7:0] y;

  constraint c_size {
    x.size() == 32;
    dly.size() == 4;
  }
  constraint c_dly {
    soft dmax == 5;
    foreach (dly[i]) dly[i] inside {[1 : dmax]};
  }
  // Two of these conflict with hard constraints, apart from each other
  constraint c_x {
    foreach (x[i]) soft x[i] == i;
    x[5] != 5;
    x[20] != 20;
  }
  // The later soft has priority
  constraint c_y {
    soft y == 1;
    soft y == 2;
  }
  // Highest priority, but conflicts with dly[i] >= 1
  constraint c_late {soft dmax == 0;}
endclass

class Obj;
  rand bit [7:0] v;
  rand bit [7:0] u;  // In no constraint
endclass

// The solver's own sampling ties each u to a random value after the relaxation
class Owner;
  rand Obj objs[2];
  rand bit [7:0] s;
  constraint c_objs {foreach (objs[i]) objs[i].v < 8'd100;}
  constraint c_s {soft s == 8'd7;}
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
endclass

// A queue whose size the constraints leave a choice of, bounded after the relaxation, and a
// soft
class WithSize;
  rand byte unsigned q[$];
  rand bit [7:0] x;
  constraint both {
    q.size() inside {2, 16};
    soft x == 8'h73;
  }
endclass

// Elements whose sum is fixed, each with a dist, drawn first after the relaxation, and a soft
class PinSoft;
  rand bit [3:0] d[6];
  rand bit [7:0] x;
  constraint s {
    d.sum() with (32'(item)) == 30;
    foreach (d[i]) d[i] dist {4'd5 := 1000, [0 : 15] :/ 1};
  }
  constraint soft_c {soft x == 8'h2b;}
  constraint c {x != 8'(d[0]);}
endclass

// A soft the hard constraints conflict with, dropped
class Dropped;
  rand bit [31:0] x;
  rand bit [31:0] y;
  constraint h {
    x != 32'h0000_0505;
    y == x + 1;
  }
  constraint s {soft x == 32'h0000_0505;}
endclass

// A size the constraints leave unbounded above, after a relaxation, and a soft that fits
class LSize;
  rand bit [7:0] q[];
  rand bit [7:0] k;
  constraint h {
    q.size() >= 3;
    foreach (q[i]) q[i] < 8'd50;
    k != 8'd1;
  }
  constraint s {soft k == 8'd9;}
endclass

// Two softs kept, flat, with a dist
class LFlat;
  rand bit [15:0] a, b;
  constraint h {
    a != b;
    a dist {[0 : 99] :/ 1, [100 : 65535] :/ 1};
  }
  constraint s {
    soft b == 16'h1234;
    soft a == 16'h0042;
  }
endclass

// Scalar phases over a kept base, a dist in the later phase and a soft
class LPhaseDist;
  rand bit [15:0] a, b, c;
  constraint h {
    a != b;
    b != c;
  }
  constraint o {
    solve a before b;
    solve b before c;
  }
  constraint d {c dist {16'h0007 := 1000, [16'h0100 : 16'hffff] :/ 1};}
  constraint s {soft a == 16'h2c2c;}
endclass

// A soft and a dist on a value whose sign a hard constraint ties to the soft's variable
class Facing;
  rand bit front_facing;
  rand bit signed [63:0] area2x;
  constraint h {
    area2x inside {[-64'sd17179869184 : 64'sd17179869184]};
    front_facing == (area2x >= 0);
  }
  constraint s {soft front_facing == 1'b1;}
  constraint d {
    area2x dist {
      64'sd17179869184 := 1,
      -64'sd17179869184 := 1,
      [-64'sd17179869184 : 64'sd17179869184] :/ 8
    };
  }
endclass

module t;
  initial begin
    Item it;
    int randomize_result;
    if ($test$plusargs("SAMPLED")) begin
      automatic Owner ow = new;
      automatic int ok = ow.randomize();
      `checkd(ok, 1);
      `checkd(ow.s, 8'd7);
      foreach (ow.objs[i]) `checkd(ow.objs[i].v < 8'd100, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
    if ($test$plusargs("SIZES")) begin
      automatic WithSize ws = new;
      repeat (4) begin
        randomize_result = ws.randomize();
        `checkd(randomize_result, 1);
        `checkd(ws.x, 8'h73);
        `checkd(ws.q.size() == 2 || ws.q.size() == 16, 1'b1);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
    if ($test$plusargs("PINS")) begin
      automatic PinSoft ps = new;
      repeat (4) begin
        randomize_result = ps.randomize();
        `checkd(randomize_result, 1);
        `checkd(ps.x, 8'h2b);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
    if ($test$plusargs("DROPPED")) begin
      automatic Dropped dr = new;
      randomize_result = dr.randomize();
      `checkd(randomize_result, 1);
      `checkd(dr.x != 32'h0505, 1'b1);
      `checkd(dr.y, dr.x + 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
    if ($test$plusargs("LSIZE")) begin
      automatic LSize ls = new;
      repeat (3) begin
        randomize_result = ls.randomize();
        `checkd(randomize_result, 1);
        `checkd(ls.k, 8'd9);
        `checkd(ls.q.size() >= 3, 1'b1);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
    if ($test$plusargs("LFLAT")) begin
      automatic LFlat lf = new;
      repeat (4) begin
        randomize_result = lf.randomize();
        `checkd(randomize_result, 1);
        `checkd(lf.a, 16'h0042);
        `checkd(lf.b, 16'h1234);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
    if ($test$plusargs("LPHASEDIST")) begin
      automatic LPhaseDist lp = new;
      automatic int sevens = 0;
      repeat (20) begin
        randomize_result = lp.randomize();
        `checkd(randomize_result, 1);
        `checkd(lp.a, 16'h2c2c);
        sevens += int'(lp.c == 16'h0007);
      end
      // Weighted 1000 to about 65 in all
      `checkd(sevens >= 15, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
    if ($test$plusargs("FACING")) begin
      automatic Facing fa = new;
      repeat (4) begin
        randomize_result = fa.randomize();
        `checkd(randomize_result, 1);
        `checkd(fa.front_facing, 1'b1);
        `checkd(fa.area2x >= 0, 1'b1);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
    it = new;
    repeat (2) begin
      randomize_result = it.randomize();
      `checkd(randomize_result, 1);
      `checkd(it.dmax, 5);
      `checkd(it.y, 2);
      foreach (it.x[i]) begin
        // x[5] and x[20] cannot keep their soft
        if (i != 5 && i != 20) `checkd(it.x[i], i);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
