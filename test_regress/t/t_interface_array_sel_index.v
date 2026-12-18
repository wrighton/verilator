// DESCRIPTION: Verilator: Verilog Test module
//
// Constant selects of elements of interface arrays with negative and descending ranges, by
// indexes of various widths and signedness
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  logic [7:0] x;
endinterface

module t;
  ifc i[-2:1] ();
  ifc j[1:-2] ();
  virtual ifc v;
  initial begin
    i[-1].x = 8'd11;
    i[-2].x = 8'd22;
    i[1].x = 8'd33;
    j[-1].x = 8'd44;
    j[1].x = 8'd55;
    #1;
    v = i[-64'sd1];
    `checkh(v.x, 8'd11);
    v = i[1];
    `checkh(v.x, 8'd33);
    v = j[-64'sd1];
    `checkh(v.x, 8'd44);
    v = i[-2];
    `checkh(v.x, 8'd22);
    v = i[2'sb11];
    `checkh(v.x, 8'd11);
    v = j[1];
    `checkh(v.x, 8'd55);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
