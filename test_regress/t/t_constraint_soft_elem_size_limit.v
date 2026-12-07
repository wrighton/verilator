// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A soft constraint leaving the size of an element unbounded above, solved over the limit on
// sizes, then bounded to the limit, which is not a power of two, as the soft constraint allows
// only it
class C;
  rand int qq[2][$];
  constraint size_c {soft qq[0].size() > 4;}
endclass

module t;
  initial begin
    automatic C c = new;
    automatic int randomize_result;
    for (int i = 0; i < 8; ++i) begin
      c.qq[0] = '{};
      randomize_result = c.randomize();
      `checkd(randomize_result, 1);
      `checkd(c.qq[0].size(), 5);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
