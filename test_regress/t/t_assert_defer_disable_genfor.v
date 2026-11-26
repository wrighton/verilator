// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A disable of a block in one iteration of a generate loop drops the deferred assertion reports
// pending in that iteration only (IEEE 1800-2023 16.4.4)

module t;
  int observed = 0;
  function automatic void count(ref int n);
    n = n + 1;
  endfunction
  for (genvar i = 0; i < 2; ++i) begin : g
    initial begin : b
      if (i == 1) begin
        #0;
        disable b;
      end
      assert #0 (0)
      else count(observed);
    end
  end
  initial begin
    #2;
    `checkd(observed, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
