// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Entry;
  rand bit [7:0] x;
endclass

// Selects elements by two index expressions
class Member;
  rand Entry arr[4];
  rand bit [7:0] y;
  constraint c_arr {
    foreach (arr[i]) if (i < 2) arr[(i * 2) / 2].x != arr[(i * 2) / 2 + 1].x;
    foreach (arr[i]) arr[i].x < 8'd3;
    y < 8'd3;
  }
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
  function bit ok();
    foreach (arr[i]) if (arr[i].x >= 3) return 0;
    for (int i = 0; i < 2; ++i) if (arr[i].x == arr[i + 1].x) return 0;
    return 1;
  endfunction
endclass

// Its constraint selects the member's elements, so the member's constraints are solved with it
class Holder;
  rand Member m;
  rand bit [7:0] k;
  constraint c_k {k == m.arr[0].x;}
  function new();
    m = new;
  endfunction
endclass

// Its object is selected through a handle above the member's handle
class Wrap;
  rand Member m;
  function new();
    m = new;
  endfunction
endclass

class WrapHolder;
  rand Wrap w;
  rand bit [7:0] k;
  constraint c_k {
    k == w.m.arr[0].x;
    k == 2;
  }
  function new();
    w = new;
  endfunction
endclass

// Selects the member's value member, which its constraints keep below the value asked
class ValueHolder;
  rand Member m;
  rand bit [7:0] k;
  constraint c_k {
    k == m.y;
    k == 9;
  }
  function new();
    m = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder holder = new;
    automatic WrapHolder wrapHolder = new;
    automatic ValueHolder valueHolder = new;
    automatic int randomize_result;
    repeat (20) begin
      randomize_result = holder.randomize();
      `checkd(randomize_result, 1);
      `checkd(holder.k, holder.m.arr[0].x);
      `checkd(holder.m.ok(), 1);
      randomize_result = wrapHolder.randomize();
      `checkd(randomize_result, 1);
      `checkd(wrapHolder.w.m.arr[0].x, 2);
      `checkd(wrapHolder.w.m.ok(), 1);
      randomize_result = valueHolder.randomize();
      `checkd(randomize_result, 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
