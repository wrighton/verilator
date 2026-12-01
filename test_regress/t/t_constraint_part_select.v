// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Part-selects from positions known when randomize() is called: in range, partly above or
// below the value, whose bits there read zero, and outside it
class StatePos;
  rand bit [63:0] x;
  rand bit [99:0] y;
  int k;
  int m;
  bit [7:0] vx;
  bit [11:0] vy;
  constraint c {
    x[k+:8] == vx;
    y[m+:12] == vy;
  }
endclass

// Part-selects from random positions
class RandPos;
  rand bit [62:0] x;
  rand bit [5:0] k;
  rand bit signed [7:0] j;
  bit [7:0] vx;
  constraint c {
    x[k+:8] == vx;
    x[j+:4] == 4'h8;
    j == -2;
  }
endclass

// A part-select from a position given by a function with side effects, called once
class CallPos;
  rand bit [99:0] x;
  int calls;
  function int nexti();
    ++calls;
    return calls % 90;
  endfunction
  constraint c {x[nexti()+:8] == 8'hc3;}
endclass

module t;
  initial begin
    automatic StatePos o = new;
    int randomize_result;
    o.k = 8;
    o.m = 40;
    o.vx = 8'h0f;
    o.vy = 12'h3c5;
    randomize_result = o.randomize();
    `checkd(randomize_result, 1);
    `checkh(o.x[15:8], 8'h0f);
    `checkh(o.y[51:40], 12'h3c5);
    o.k = 60;
    o.m = 94;
    o.vy = 12'h03f;
    randomize_result = o.randomize();
    `checkd(randomize_result, 1);
    `checkh(o.x[63:60], 4'hf);
    `checkh(o.y[99:94], 6'h3f);
    o.m = 95;
    randomize_result = o.randomize();
    `checkd(randomize_result, 0);
    o.k = -4;
    o.m = -2;
    o.vx = 8'hf0;
    o.vy = 12'hff0;
    randomize_result = o.randomize();
    `checkd(randomize_result, 1);
    `checkh(o.x[3:0], 4'hf);
    `checkh(o.y[9:0], 10'h3fc);
    o.k = 64;
    o.m = 100;
    o.vx = 8'h00;
    o.vy = 12'h000;
    randomize_result = o.randomize();
    `checkd(randomize_result, 1);
    o.vx = 8'h01;
    randomize_result = o.randomize();
    `checkd(randomize_result, 0);
    o.k = 200;
    o.m = -40;
    randomize_result = o.randomize();
    `checkd(randomize_result, 0);
    o.vx = 8'h00;
    o.vy = 12'h001;
    randomize_result = o.randomize();
    `checkd(randomize_result, 0);
    o.vy = 12'h000;
    randomize_result = o.randomize();
    `checkd(randomize_result, 1);
  end

  initial begin
    automatic RandPos o = new;
    int randomize_result;
    o.vx = 8'ha5;
    repeat (4) begin
      randomize_result = o.randomize() with {k == 20;};
      `checkd(randomize_result, 1);
      `checkd(o.k, 20);
      `checkh(o.x[27:20], 8'ha5);
      `checkd(o.j, -2);
      `checkh(o.x[1:0], 2'h2);
    end
    o.vx = 8'h15;
    randomize_result = o.randomize() with {k == 60;};
    `checkd(randomize_result, 0);
    o.vx = 8'h07;
    randomize_result = o.randomize() with {k == 60;};
    `checkd(randomize_result, 1);
    `checkh(o.x[62:60], 3'h7);
    begin
      automatic CallPos c = new;
      for (int i = 1; i <= 3; ++i) begin
        randomize_result = c.randomize();
        `checkd(randomize_result, 1);
        `checkd(c.calls, i);
        `checkh(c.x[i+:8], 8'hc3);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
