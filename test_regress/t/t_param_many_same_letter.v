// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The 27th and the 52nd parameter with one first letter, each overridden in its own instance,
// make different specializations (IEEE 1800-2023 23.10, 8.25)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

module sub #(
    parameter int P0 = 0,
    parameter int P1 = 0,
    parameter int P2 = 0,
    parameter int P3 = 0,
    parameter int P4 = 0,
    parameter int P5 = 0,
    parameter int P6 = 0,
    parameter int P7 = 0,
    parameter int P8 = 0,
    parameter int P9 = 0,
    parameter int P10 = 0,
    parameter int P11 = 0,
    parameter int P12 = 0,
    parameter int P13 = 0,
    parameter int P14 = 0,
    parameter int P15 = 0,
    parameter int P16 = 0,
    parameter int P17 = 0,
    parameter int P18 = 0,
    parameter int P19 = 0,
    parameter int P20 = 0,
    parameter int P21 = 0,
    parameter int P22 = 0,
    parameter int P23 = 0,
    parameter int P24 = 0,
    parameter int P25 = 0,
    parameter int P26 = 0,
    parameter int P27 = 0,
    parameter int P28 = 0,
    parameter int P29 = 0,
    parameter int P30 = 0,
    parameter int P31 = 0,
    parameter int P32 = 0,
    parameter int P33 = 0,
    parameter int P34 = 0,
    parameter int P35 = 0,
    parameter int P36 = 0,
    parameter int P37 = 0,
    parameter int P38 = 0,
    parameter int P39 = 0,
    parameter int P40 = 0,
    parameter int P41 = 0,
    parameter int P42 = 0,
    parameter int P43 = 0,
    parameter int P44 = 0,
    parameter int P45 = 0,
    parameter int P46 = 0,
    parameter int P47 = 0,
    parameter int P48 = 0,
    parameter int P49 = 0,
    parameter int P50 = 0,
    parameter int P51 = 0
) (
    output int o
);
  assign o = P26 + 100 * P51;
endmodule

class Cls #(
    int P0 = 0,
    int P1 = 0,
    int P2 = 0,
    int P3 = 0,
    int P4 = 0,
    int P5 = 0,
    int P6 = 0,
    int P7 = 0,
    int P8 = 0,
    int P9 = 0,
    int P10 = 0,
    int P11 = 0,
    int P12 = 0,
    int P13 = 0,
    int P14 = 0,
    int P15 = 0,
    int P16 = 0,
    int P17 = 0,
    int P18 = 0,
    int P19 = 0,
    int P20 = 0,
    int P21 = 0,
    int P22 = 0,
    int P23 = 0,
    int P24 = 0,
    int P25 = 0,
    int P26 = 0,
    int P27 = 0,
    int P28 = 0,
    int P29 = 0,
    int P30 = 0,
    int P31 = 0,
    int P32 = 0,
    int P33 = 0,
    int P34 = 0,
    int P35 = 0,
    int P36 = 0,
    int P37 = 0,
    int P38 = 0,
    int P39 = 0,
    int P40 = 0,
    int P41 = 0,
    int P42 = 0,
    int P43 = 0,
    int P44 = 0,
    int P45 = 0,
    int P46 = 0,
    int P47 = 0,
    int P48 = 0,
    int P49 = 0,
    int P50 = 0,
    int P51 = 0
);
  static function int o();
    return P26 + 100 * P51;
  endfunction
endclass

module t;
  int sub_a, sub_b;
  sub #(.P26(5)) u_sub_a (.o(sub_a));
  sub #(.P51(5)) u_sub_b (.o(sub_b));
  initial begin
    #1;
    `checkd(sub_a, 5);
    `checkd(sub_b, 500);
  end

  initial begin
    `checkd(Cls#(.P26(5))::o(), 5);
    `checkd(Cls#(.P51(5))::o(), 500);
  end

  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
