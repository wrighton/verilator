// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

package pkg;
endpackage

class Base;
endclass

module t #(
    parameter int CFG = 1
);
  int seen;
  if (CFG == 1) begin : g
    // Bad: references into a class or package, and a disable target, not found
    class C extends Base;
      function int f();
        return this.nosuch_m + super.nosuch_s;
      endfunction
    endclass
    initial begin
      seen = pkg::nosuch_p;
      disable nosuch.blk;
    end
  end
endmodule
