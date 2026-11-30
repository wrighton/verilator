// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Solve-before of the members of a member object of a member object, solved by the global
// constraints of the outer object (IEEE 1800-2023 18.5.8, 18.5.9)

class Leaf;
  rand bit [7:0] x;
  rand bit y;
  constraint c_order {
    solve y before x;
    y -> x == 0;
  }
endclass

class Mid;
  rand Leaf f;
  function new();
    f = new;
  endfunction
endclass

class Outer;
  rand Mid g;
  rand bit [3:0] w;
  function new();
    g = new;
  endfunction
endclass

// Three levels down
class Top;
  rand Outer o;
  function new();
    o = new;
  endfunction
endclass

// The order given by the outer object itself
class OuterOrder;
  rand Mid g;
  rand bit [3:0] w;
  constraint c_w {
    solve g.f.y before w;
    g.f.y -> w == 0;
  }
  function new();
    g = new;
  endfunction
endclass

module t;
  initial begin
    automatic Outer o = new;
    automatic OuterOrder oo = new;
    automatic Top tp = new;
    int randomize_result;
    int ones, oo_ones, tp_ones;
    ones = 0;
    oo_ones = 0;
    tp_ones = 0;
    repeat (100) begin
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      if (o.g.f.y) `checkd(o.g.f.x, 0);
      ones += int'(o.g.f.y);
      randomize_result = oo.randomize();
      `checkd(randomize_result, 1);
      if (oo.g.f.y) begin
        `checkd(oo.g.f.x, 0);
        `checkd(oo.w, 0);
      end
      oo_ones += int'(oo.g.f.y);
      randomize_result = tp.randomize();
      `checkd(randomize_result, 1);
      if (tp.o.g.f.y) `checkd(tp.o.g.f.x, 0);
      tp_ones += int'(tp.o.g.f.y);
    end
    // With y solved first, it is 1 about half of the time
    `checkd(ones > 25 && ones < 75, 1'b1);
    `checkd(oo_ones > 25 && oo_ones < 75, 1'b1);
    `checkd(tp_ones > 25 && tp_ones < 75, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
