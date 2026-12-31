// DESCRIPTION: Verilator: Force of a top-level port with members in nested structs
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    // Top-level port, whose force read signal is not a port
    input logic [7:0] p  /*verilator forceable*/  /*verilator public_flat_rw*/
);
  initial begin
    `checkh(p, 8'h0);
    force p = 8'h5a;
    #1;
    `checkh(p, 8'h5a);
    release p;
    #1;
    `checkh(p, 8'h0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
