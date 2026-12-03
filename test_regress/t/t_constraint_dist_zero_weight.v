// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A dist whose weights are all zero allows no value: a value of total weight zero is constrained
// out, as is a value the list does not name (IEEE 1800-2023 18.5.3)
class HardExpr;
  rand bit [7:0] x, offset;
  constraint c {
    offset == 0;
    (x + offset) dist {8'd1 := 0, 8'd2 := 0};
  }
endclass

class HardVar;
  rand bit [7:0] x, y;
  constraint c {
    x dist {8'd1 := 0, [8'd2 : 8'd5] :/ 0};
    x + y == 8'd10;
  }
endclass

class SoftAll;
  rand bit [7:0] x;
  constraint c {
    x < 8'd9;
    soft x dist {8'd1 := 0, 8'd2 := 0};
  }
endclass

class Mixed;
  rand bit [7:0] x, offset;
  constraint c {
    offset == 0;
    (x + offset) dist {8'd1 := 0, 8'd2 := 3, [8'd5 : 8'd7] :/ 0, 8'd9 := 1};
  }
endclass

class Guarded;
  rand bit [7:0] x;
  rand bit c;
  constraint k {c -> x dist {8'd1 := 0};}
endclass

module t;
  initial begin
    automatic HardExpr he = new;
    automatic HardVar hv = new;
    automatic SoftAll sa = new;
    automatic Mixed mx = new;
    automatic Guarded gd = new;
    automatic int ok;
    ok = he.randomize();
    `checkd(ok, 0);
    ok = hv.randomize();
    `checkd(ok, 0);
    repeat (20) begin
      ok = sa.randomize();
      `checkd(ok, 1);
      `checkd(sa.x < 8'd9, 1'b1);
      ok = mx.randomize();
      `checkd(ok, 1);
      `checkd((mx.x inside {8'd2, 8'd9}), 1'b1);
      ok = gd.randomize();
      `checkd(ok, 1);
      `checkd(gd.c, 1'b0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
