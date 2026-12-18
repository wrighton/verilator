// DESCRIPTION: Verilator: Verilog Test module
//
// Members of elements of an array of interface instances selected by constant indexes of
// signed narrow types
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  logic [7:0] x;
endinterface

module t;
  localparam logic signed [0:0] PS = 1'sb1;
  localparam logic signed [1:0] PN = -2'sd1;
  ifc i[-2:1] ();
  ifc j[0:1][-1:0] ();
  initial begin
    i[-2].x = 22;
    i[-1].x = 11;
    i[0].x = 66;
    i[1].x = 33;
    j[1][-1].x = 44;
    j[1][0].x = 55;
    #1;
    `checkd(i[1'(signed'(1'sb1))].x, 11);
    `checkd(i[$signed(1'b1)].x, 11);
    `checkd(i[PS].x, 11);
    `checkd(i[PN].x, 11);
    `checkd(i[2'(signed'(2'sb10))].x, 22);
    `checkd(i[1'sb1].x, 11);
    `checkd(i[1'd0].x, 66);
    `checkd(i[1].x, 33);
    `checkd(i[1'b1].x, 33);
    `checkd(j[1][$signed(1'b1)].x, 44);
    `checkd(j[$signed(2'b01)][1'sb0].x, 55);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
