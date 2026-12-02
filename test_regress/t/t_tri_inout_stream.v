// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An inout port read through a streaming concatenation into an inout port of an instance
module leaf (
    inout wire [2:0] p
);
endmodule

module mid (
    inout wire [2:0] io
);
  wire [2:0] b = {<<{io}};
  leaf l (b);
endmodule

module t;
  logic [2:0] d = 3'b011;
  wire [2:0] n = d;
  mid m (n);
  initial begin
    #1;
    `checkh(m.b, 3'b110);
    d = 3'b001;
    #1;
    `checkh(m.l.p, 3'b100);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
