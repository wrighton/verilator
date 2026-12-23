// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The last function of the top scope has many branches using traced variables
module t;
  for (genvar i = 0; i < 100; ++i) begin : gen
    logic a = i % 3 == 0;
    int failed = 0;
    function automatic void fail();
      failed = i;
    endfunction
    af : assert final (a)
    else fail();
    final `checkd(failed, i % 3 == 0 ? 0 : i);
  end
  final $write("*-* All Finished *-*\n");
endmodule
