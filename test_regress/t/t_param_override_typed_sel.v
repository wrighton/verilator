// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// verilator lint_off WIDTHEXPAND

// A select of a one-bit parameter as the override of a parameter of an explicit type
// (IEEE 1800-2023 10.8, 11.5.1)

package pk;
  localparam logic [0:0] PL = 1'b1;
endpackage

module sub #(
    parameter logic [7:0] P = 8'h00
) (
    output logic [7:0] o
);
  assign o = P;
endmodule

interface ifc #(
    parameter logic [7:0] P = 8'h00
);
  logic [7:0] v = P;
endinterface

class C #(
    parameter logic [7:0] P = 8'h00
);
  static function logic [7:0] get();
    return P;
  endfunction
endclass

module t #(
    parameter logic [0:0] G = 1'b1
);
  localparam logic [0:0] L = 1'b1;
  localparam bit [1:1] B = 1'b1;
  logic [7:0] o_named, o_ordered, o_part, o_param, o_pkg, o_range;
  sub #(.P(L[0])) u_named (.o(o_named));
  sub #(L[0]) u_ordered (.o(o_ordered));
  sub #(.P(L[0:0])) u_part (.o(o_part));
  sub #(.P(G[0])) u_param (.o(o_param));
  sub #(.P(pk::PL[0])) u_pkg (.o(o_pkg));
  sub #(.P(B[1])) u_range (.o(o_range));
  ifc #(.P(L[0])) u_ifc ();
  virtual ifc #(.P(L[0])) vi;

  initial begin
    vi = u_ifc;
    #1;
    `checkh(o_named, 8'h01);
    `checkh(o_ordered, 8'h01);
    `checkh(o_part, 8'h01);
    `checkh(o_param, 8'h01);
    `checkh(o_pkg, 8'h01);
    `checkh(o_range, 8'h01);
    `checkh(vi.v, 8'h01);
    `checkh(C#(.P(L[0]))::get(), 8'h01);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
