// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Class packages whose static members hold what is allocated once the model is evaluated
package pa;
  class A;
    static int m[int] = '{1: 10, 2: 20};
    static function int get(int k);
      return m[k];
    endfunction
  endclass
endpackage

class B;
  static int q[$] = '{3, 4, 5};
endclass

module t;
  initial begin
    if (pa::A::get(2) != 20) $stop;
    if (B::q.size() != 3) $stop;
    B::q.push_back(6);
  end
endmodule
