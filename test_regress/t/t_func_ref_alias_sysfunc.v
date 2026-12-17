// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A system function reading and writing an argument passed by reference, as a seed, reads what
// was assigned before to the variable it refers to (IEEE 1800-2023 13.5.2)
class C;
  static int x;
  static function int uniform(ref int seed);
    x = 12345;
    uniform = $dist_uniform(seed, 1, 1000000);
    x = 77;
  endfunction
  static function int random(ref int seed);
    x = 555;
    random = $random(seed);
    x = 9;
  endfunction
endclass

module t;
  initial begin
    int seed;
    int expected;
    int got;
    seed = 12345;
    expected = $dist_uniform(seed, 1, 1000000);
    C::x = 6;
    got = C::uniform(C::x);
    `checkd(got, expected);
    `checkd(C::x, 77);
    seed = 555;
    expected = $random(seed);
    C::x = 6;
    got = C::random(C::x);
    `checkd(got, expected);
    `checkd(C::x, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
