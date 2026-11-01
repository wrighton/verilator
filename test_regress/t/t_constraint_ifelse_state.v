// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// if / else-if constraints whose conditions call functions of non-rand objects

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef enum int {TOP, BOTTOM, HIGH, LOW} side_e;

class Point;
  rand int unsigned x;
  rand int unsigned y;
  function bit is_low_end();
    return x == 1;
  endfunction
  function bit is_high_end();
    return x == 4;
  endfunction
endclass

class End;
  rand side_e side;
  rand Point point;
  function new();
    point = new;
  endfunction
endclass

// Only state values in the if / else-if (non-rand handles)
class Line;
  Point mid;
  End first;
  End second;
  rand int unsigned other;
  function new();
    mid = new;
    first = new;
    second = new;
  endfunction
  constraint c_rng { other < 10; }
  constraint c_dep {
    if (!mid.is_low_end() && (first.side == LOW)) {
      if (second.side inside {TOP, BOTTOM}) { second.point.x >= mid.x; }
    }
    else if (!mid.is_high_end() && (first.side == HIGH)) {
      if (second.side inside {TOP, BOTTOM}) { second.point.x <= mid.x; }
    }
  }
endclass

// State conditions selecting constraints on rand members
class Item;
  Point cfg;
  rand int unsigned a;
  rand int unsigned b;
  function new();
    cfg = new;
  endfunction
  constraint c_a {
    if (cfg.is_low_end()) { a < 5; }
    else if (cfg.is_high_end()) { a inside {[10:12]}; }
    else { a == 100; }
  }
  constraint c_b {
    soft b == 7;
    if (cfg.is_low_end()) { soft b == 3; }
    else if (cfg.is_high_end()) { soft b == 4; }
  }
endclass

module t;
  initial begin
    automatic Line p = new;
    automatic Item it = new;
    automatic int randomize_result;

    p.mid.x = 2;
    p.first.side = LOW;
    p.second.side = TOP;
    p.second.point.x = 3;
    randomize_result = p.randomize();
    `checkd(randomize_result, 1);
    `checkd(p.other < 10, 1);
    p.second.point.x = 1;  // Violates the LOW rule
    randomize_result = p.randomize();
    `checkd(randomize_result, 0);
    p.first.side = HIGH;  // Satisfies the HIGH rule
    randomize_result = p.randomize();
    `checkd(randomize_result, 1);
    p.mid.x = 4;  // At the high end: no rule
    p.second.point.x = 9;
    randomize_result = p.randomize();
    `checkd(randomize_result, 1);

    it.cfg.x = 1;
    repeat (5) begin
      randomize_result = it.randomize();
      `checkd(randomize_result, 1);
      `checkd(it.a < 5, 1);
      `checkd(it.b, 3);
    end
    it.cfg.x = 4;
    repeat (5) begin
      randomize_result = it.randomize();
      `checkd(randomize_result, 1);
      `checkd(it.a >= 10 && it.a <= 12, 1);
      `checkd(it.b, 4);
      randomize_result = it.randomize() with {
        if (cfg.is_low_end()) { a == 0; }
        else if (cfg.is_high_end()) { a == 11; }
      };
      `checkd(randomize_result, 1);
      `checkd(it.a, 11);
    end
    it.cfg.x = 3;
    randomize_result = it.randomize();
    `checkd(randomize_result, 1);
    `checkd(it.a, 100);
    `checkd(it.b, 7);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
