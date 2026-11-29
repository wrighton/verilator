// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A constraint name used as a value; in a 'with' constraint the object's names are found first
// (IEEE 1800-2023 18.7.1), so 'k' is constraint D::k, not the loop variable

class D;
  rand bit [7:0] w;
  constraint k {w < 100;}
  constraint c {w > 1;}
  function int bad();
    return int'(c);  // BAD: constraint used as a value
  endfunction
endclass

module t;
  initial begin
    automatic D d = new;
    int ok;
    for (int k = 0; k < 3; k++) begin
      ok = d.randomize() with {w > k;};  // BAD: 'k' is constraint D::k
      for (bit [7:0] j = 0; j < 2; j++) begin
        ok = d.randomize() with {w > j + k;};  // BAD: 'k' is constraint D::k
      end
    end
    ok = d.k + 1;  // BAD: constraint used as a value
    $finish;
  end
endmodule
