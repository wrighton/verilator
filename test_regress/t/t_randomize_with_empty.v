// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A randomize() of an object with an empty constraint block, restricted or not, randomizes as
// one with no block (IEEE 1800-2023 18.7)

class Base;
  rand bit [3:0] q;
  rand bit [3:0] r;
  constraint base_c {
    q < 4'd10;
    r == q;
  }
endclass

class Derived extends Base;
  bit tag[1];
  constraint marker_c {if (tag[0]) q < 4'd5;}
endclass

module t;
  initial begin
    Base b;
    Derived d;
    int randomize_result;
    bit [15:0] seen;
    b = new;
    seen = 0;
    repeat (20) begin
      randomize_result = b.randomize() with () {};
      `checkd(randomize_result, 1);
      `checkd(b.q < 4'd10 && b.r == b.q, 1);
      seen[b.q] = 1;
      randomize_result = b.randomize() with {};
      `checkd(randomize_result, 1);
      `checkd(b.q < 4'd10 && b.r == b.q, 1);
      seen[b.q] = 1;
    end
    `checkd($countones(seen) > 1, 1);
    // Of a derived object through a base handle, with the derived class's constraints
    d = new;
    d.tag[0] = 1;
    b = d;
    seen = 0;
    repeat (20) begin
      randomize_result = b.randomize() with () {};
      `checkd(randomize_result, 1);
      `checkd(d.q < 4'd5 && d.r == d.q, 1);
      seen[d.q] = 1;
    end
    `checkd($countones(seen) > 1, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
