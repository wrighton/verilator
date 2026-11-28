// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The left-hand side of a continuous assignment implicitly declares a net, so
// its own right-hand side may refer to it (IEEE 1800-2023 6.10)

module t #(
    parameter bit P = 1'b1
);
  assign x = {$bits(x){1'b1}};

  // Also local to a generate block, of each alternative
  if (P) begin : g
    assign y = {$bits(y){1'b1}} ^ 1'b1;
  end
  else begin : g
    assign y = 1'b1;
  end

  initial begin
    #1;
    `checkh(x, 1'b1);
    `checkh(g.y, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
