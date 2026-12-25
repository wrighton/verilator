// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A loop writing every bit of an automatic variable keeps its initialization: that also clears
// the bits of its storage beyond its width
module t;
  int bad = 0;
  logic [6:0] a;
  logic [70:0] c;
  class K;
    static function automatic logic [70:0] f(input logic [6:0] x);
      logic [70:0] r;
      for (int i = 0; i < 71; ++i) r[i] = x[i%7];
      return r;
    endfunction
  endclass
  initial begin
    for (int k = 0; k < 100; ++k) begin
      a = 7'(k);
      // Leave a stack that isn't zero
      $c("[]() __attribute__((noinline)) { volatile char b[8192];",
         " for (int i = 0; i < 8192; ++i) b[i] = (char)0xff; }();");
      c = K::f(a);
      if ($countones(c) != 10 * $countones(a) + $countones(a[0])) ++bad;
    end
    if (bad != 0) begin
      $write("%%Error: %0d wrong values\n", bad);
      $stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
