// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Constants that read a constant whose value is in the scope of a specialized class

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef enum int {
  RED = 1,
  GREEN = 4,
  BLUEISH = 9
} color_t;

class Lookup #(
    int N = 3
);
  static function int after(color_t color);
    return color.next();
  endfunction
  static function int plus(int value);
    return value + N;
  endfunction
endclass

// In the body of a class
class Body #(
    int N = 5
);
  localparam color_t COLOR = color_t'(Lookup#(N)::after(GREEN));
  localparam int LENGTH = COLOR.name().len();
  localparam int TWICE = LENGTH * 2;
endclass

// In its parameter list
class Header #(
    int N = 5,
    localparam color_t COLOR = color_t'(Lookup#(N)::plus(1) > 4 ? 4 : 9),
    localparam int LENGTH = COLOR.name().len()
);
  static function int length();
    return LENGTH;
  endfunction
endclass

// Reading more than one
class Both #(
    int N = 5
);
  localparam color_t FIRST = color_t'(Lookup#(N)::after(GREEN));
  localparam color_t SECOND = color_t'(Lookup#(N)::after(RED));
  localparam int LENGTHS = SECOND.name().len() * 10 + FIRST.name().len();
endclass

module sub #(
    parameter int N = 5
) ();
  localparam color_t COLOR = color_t'(Lookup#(N)::after(GREEN) > N ? 4 : 9);
  localparam int LENGTH = COLOR.name().len();
endmodule

module t;
  Body #(1) body1;
  Body #(2) body2;
  Body #(3) body3;
  Body #(4) body4;
  sub #(7) sub7 ();
  sub #(12) sub12 ();

  initial begin
    `checkd(body1.LENGTH, 7);
    `checkd(body2.TWICE, 14);
    `checkd(body3.LENGTH, 7);
    `checkd(body4.TWICE, 14);
    `checkd(Header#(7)::length(), 5);
    `checkd(Header#(2)::length(), 7);
    `checkd(Both#(7)::LENGTHS, 57);
    `checkd(sub7.LENGTH, 5);
    `checkd(sub12.LENGTH, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
