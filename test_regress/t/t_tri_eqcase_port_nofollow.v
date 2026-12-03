// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module lin (
    input [2:0] i
);
endmodule

// An inout port passed through an alias and through a wired net, which the enable of a
// connection does not follow: driven where assigned
module nofollow (
    inout [2:0] io
);
  wire [2:0] b = io;
  wire [2:0] bn;
  alias b = bn;
  lin u_alias (.i(bn));
  wand [2:0] a;
  assign a = io;
  assign a = 3'b111;
  wire [2:0] an = a;
  lin u_wand (.i(an));
endmodule

module t;
  logic en = 1'b0;
  logic [2:0] v = 3'b101;
  wire [2:0] w;
  assign w = en ? v : 3'bz;
  nofollow u (.io(w));

  initial begin
    en = 1'b1;
    #1;
    `checkh(u.u_alias.i[0] !== 1'bz, 1'b1);
    `checkh(u.u_wand.i[0] !== 1'bz, 1'b1);
    v = 3'b010;
    #1;
    `checkh(u.u_alias.i[0] !== 1'bz, 1'b1);
    `checkh(u.u_wand.i[0] !== 1'bz, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
