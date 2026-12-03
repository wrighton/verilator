// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls;
  rand int x;
  rand int y;
  constraint c_unique {unique {x, y, [2 +/- 1]};}
endclass

module t;
  int n;
  function int f();
    ++n;
    return n;
  endfunction

  function int g();
    return 5;
  endfunction

  typedef real rt;
  rt rr = 2.4;
  bit [7:0] a8 = 8'd254;
  int i = 254;
  real r = 2.5;
  int z = 0;
  real rz = 0.0;

  initial begin
    if (3 inside {[f() +/- 2]}) $stop;
    if (3 inside {[$urandom +/- 1]}) $stop;
    if (3 inside {[2 +/- g()]}) $stop;
    // verilator lint_off REALCVT
    if (rr inside {[64'sd2 +/- 64'sd0]}) $stop;
    // verilator lint_on REALCVT
    if (a8 inside {[2 +/- 4]}) $stop;
    if (i inside {[a8 +/- 3]}) $stop;
    // verilator lint_off WIDTHEXPAND
    if (a8 inside {[a8 +/- 3], 1000}) $stop;
    if (r inside {[2 +/- 1]}) $stop;
    if (i inside {[2.0 +/- 1]}) $stop;
    // verilator lint_on WIDTHEXPAND
    if (z inside {3, [f() +/- 1]}) $stop;
    if (z dist {[2 +/- f()] := 1}) $stop;
    case (i) inside
      [10.0 +/- 2.0]: $stop;
      default: ;
    endcase
    case (r) inside
      [r +/- 2.0]: $stop;
      default: ;
    endcase
    case (rz) inside
      7.5, [0.0 +/- 0.5]: $stop;
    endcase
    begin
      automatic Cls c = new;
      int ok;
      ok = c.randomize();
      if (ok != 1 || c.x == c.y) $stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
