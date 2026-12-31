// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

class Packet;
  rand int x;
  rand int y;

  bit signed [2:0] e = 1;
  bit [8:0] b = 9'h1ff;
  rand bit signed [8:0] z;

  constraint c_power {x ** y < 10000;}
  constraint c_state {z inside {(b ** e)};}
  constraint c_exp_xz {y != x ** 4'bx01;}
  constraint c_base2_xz {y != 2 ** 4'bx01;}
  constraint c_base2_signed_xz {z inside {2 ** 4'sb10x0, [1 : 32'd2 ** 4'bz]};}
  constraint c_base2_dist {z dist {2 ** 4'bx := 1};}
  constraint c_base_xz {y != 32'bx0 ** 4'bx01;}
  constraint c_base_xz_state {y != 32'bx0 ** e;}
endclass

module t;

  Packet p;

  initial begin
    p = new;
    void'(p.randomize());
    $finish;
  end
endmodule
