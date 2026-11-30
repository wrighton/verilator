// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The cycle of a randc variable restarts when its own constraints change (IEEE 1800-2023
// 18.4.2), not when the rand_mode of another variable or a state value in another constraint
// changes; while its own rand_mode is off, its cycle pauses

class Toggle;
  randc bit [2:0] a;
  randc bit [1:0] b;
  randc bit [3:0] c;
  rand bit [3:0] x;
  rand bit [3:0] y;
  bit [3:0] lim;
  constraint ka {a != 3'd7;}
  constraint kb {b inside {[0 : 2]};}
  constraint kc {c < 4'd5;}
  constraint kx {x < 4'd9;}
  constraint ky {y != lim;}
endclass

class Holder;
  rand Toggle arr[1];
  function new();
    arr[0] = new;
  endfunction
endclass

// Off before the first call
class Cold;
  static randc bit [1:0] s;
  randc bit [2:0] o;
  constraint ks {s != 2'd3;}
  constraint ko {o < 3'd5;}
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
    int randomize_result;

    // b and x off for 2 of every 9 calls each, at different calls, b from the first call on with a
    // value it did not draw, and lim changing every call: the cycles of a (7 values) and c (5
    // values) go on, and b (3 values) continues its cycle when back on, not counting its kept
    // value, in an object randomized alone and in one an object holds
    begin
      automatic Toggle tg = new;
      automatic Holder h = new;
      automatic CycleCheck checks[6];
      foreach (checks[i]) checks[i] = new(i % 3 == 0 ? 7 : i % 3 == 1 ? 3 : 5);
      for (int k = 0; k < 72; ++k) begin
        if (k % 9 == 0) begin
          tg.b.rand_mode(0);
          h.arr[0].b.rand_mode(0);
        end
        if (k % 9 == 2) begin
          tg.b.rand_mode(1);
          h.arr[0].b.rand_mode(1);
        end
        if (k % 9 == 4) begin
          tg.x.rand_mode(0);
          h.arr[0].x.rand_mode(0);
        end
        if (k % 9 == 6) begin
          tg.x.rand_mode(1);
          h.arr[0].x.rand_mode(1);
        end
        tg.lim = 4'(k % 5);
        h.arr[0].lim = 4'(k % 7);
        randomize_result = tg.randomize();
        `checkd(randomize_result, 1);
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        checks[0].draw(int'(tg.a));
        if (tg.b.rand_mode() != 0) checks[1].draw(int'(tg.b));
        checks[2].draw(int'(tg.c));
        checks[3].draw(int'(h.arr[0].a));
        if (h.arr[0].b.rand_mode() != 0) checks[4].draw(int'(h.arr[0].b));
        checks[5].draw(int'(h.arr[0].c));
      end
    end

    // A static and an instance randc variable off from before the first call keep their values,
    // then each cycles in full, not counting its kept value
    begin
      automatic Cold cd = new;
      automatic CycleCheck checkS = new(3);
      automatic CycleCheck checkO = new(5);
      cd.s.rand_mode(0);
      cd.o.rand_mode(0);
      for (int k = 0; k < 3; ++k) begin
        randomize_result = cd.randomize();
        `checkd(randomize_result, 1);
        `checkd(cd.s, 2'd0);
        `checkd(cd.o, 3'd0);
      end
      cd.s.rand_mode(1);
      cd.o.rand_mode(1);
      for (int k = 0; k < 30; ++k) begin
        randomize_result = cd.randomize();
        `checkd(randomize_result, 1);
        checkS.draw(int'(cd.s));
        checkO.draw(int'(cd.o));
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
