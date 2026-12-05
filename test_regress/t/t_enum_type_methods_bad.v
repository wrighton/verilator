// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2014 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t (/*AUTOARG*/
  // Inputs
  clk, increment
  );
  input clk;
  input [1:0] increment;

  typedef enum logic [64:0] {
                     E01 = 1,
                     E03 = 3,
                     E04 = 4,
                     E05 = 5
                     } my_t;

  my_t e;

  always @ (posedge clk) begin
    e.next(increment);
    $finish;
  end

  typedef enum logic [3:0] {N1 = 1, N2 = 2, N3 = 3} n_t;
  class Cls;
    rand n_t x;
    rand int unsigned r;
    n_t y = N2;
    constraint c_step { x == y.next(r); }
    function n_t nx(n_t v, int unsigned k);
      return v.next(k);
    endfunction
    constraint c_call { x == nx(y, r); }
    function n_t nx2(n_t v, int unsigned k);
      return nx(v, k);
    endfunction
    constraint c_call2 { x == nx2(y, r); }
  endclass

  n_t ny = N3;
  int unsigned nk = 1;
  int narr[2];
  initial ny = ny.next(narr);
  string nstr;
  initial ny = ny.next(nstr);
  initial begin
    Cls o;
    o = new;
    void'(o.randomize() with { x == ny.prev(nk); });
  end

endmodule
