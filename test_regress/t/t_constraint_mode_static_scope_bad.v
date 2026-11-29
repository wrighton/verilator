// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// constraint_mode() of a constraint that is not static with no object: through the class scope
// from outside of its class, or in a static method

class D;
  rand bit [7:0] w;
  constraint k {w < 250;}
  static function void own();
    k.constraint_mode(0);  // BAD: static method
  endfunction
endclass

class E extends D;
  static function void derived();
    D::k.constraint_mode(0);  // BAD: static method
  endfunction
endclass

class Other;
  function void unrelated();
    D::k.constraint_mode(0);  // BAD: not a derived class
  endfunction
endclass

module t;
  initial begin
    D::k.constraint_mode(0);  // BAD: no object
    $finish;
  end
endmodule
