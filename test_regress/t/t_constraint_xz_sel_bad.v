// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Constraints support only 2-state values (IEEE 1800-2023 18.3), also in a constant index or key

class FourStateSelect;
  localparam logic [1:0] IDX_X = 2'bx0;
  rand bit [3:0] bit_lit, part_lit, range_lit, bit_param, part_param, elem_value, key_value;
  rand bit [3:0] with_bit;
  rand bit [3:0] elems[4];
  rand int keyed[logic [3:0]];
  constraint c_select {
    bit_lit[2'bx0] == 1'b1;
    part_lit[2'bx1+:2] == 2'b11;
    range_lit[2'd1:2'bz0] == 2'b11;
    bit_param[IDX_X] == 1'b1;
    part_param[IDX_X+:2] == 2'b11;
    elems[2'bz1] == elem_value;
    keyed[4'bx011] == 32'(key_value);
  }
endclass

module t;
  initial begin
    FourStateSelect s;
    s = new;
    void'(s.randomize() with { with_bit[2'bz0] == 1'b1; });
  end
endmodule
