// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A read of a variable, before and after a write to it through an argument passed by reference,
// in blocks nested deep enough to be split into functions, reads the value written
// (IEEE 1800-2023 13.5.2)
package P;
  int x;
endpackage

module t;
  class C;
    function int f(ref int r, input int k);
      int z;
      int o;
      o = 0;
      if (k != 0) begin
        if (k != 2) begin
          if (k != 3) begin
            z = P::x;
            r = 11;
            o = 100 * z + P::x;
          end
        end
      end
      return o;
    endfunction
  endclass
  initial begin
    C c;
    int s;
    c = new;
    P::x = 3;
    s = c.f(P::x, 1);
    `checkd(s, 311);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
