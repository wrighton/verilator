// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Event controls on an element of an array of events selected by a variable index wake once for
// each trigger of that element, and not for triggers of the other elements

module t;
  // An automatic index in an initial block
  event evs_init[2];
  int n_init = 0;
  initial begin
    automatic int j = 1;
    forever @(evs_init[j]) n_init += 1;
  end
  initial begin
    for (int k = 0; k < 6; ++k) begin
      #1;
      ->evs_init[k%2];
    end
    #1 `checkd(n_init, 3);
  end

  // An index computed from a variable
  event evs_expr[2];
  int n_expr = 0;
  initial begin
    automatic int j = 0;
    forever @(evs_expr[j^1]) n_expr += 1;
  end
  initial begin
    for (int k = 0; k < 6; ++k) begin
      #1;
      ->evs_expr[k%2];
    end
    #1 `checkd(n_expr, 3);
  end

  initial begin
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
