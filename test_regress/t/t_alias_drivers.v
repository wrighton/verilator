// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%b exp='b%b\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Ports alias whole nets, connected to any expression
module whole (
    input wire [3:0] a,
    output wire [3:0] b
);
  alias a = b;
endmodule

module both (
    inout wire [3:0] a,
    inout wire [3:0] b
);
  alias a = b;
endmodule

module t;

  // Forces of a net, through the alias
  logic [3:0] fv = 4'h3;
  wire [3:0] fx1, fy1;
  assign fx1 = fv;
  alias fx1[3:0] = fy1;
  wire [3:0] fx2, fy2;
  assign fy2 = fv;
  alias fx2[3:0] = fy2;
  wire [3:0] fx3;
  wire [7:0] fy3;
  assign fx3 = fv;
  assign fy3[7:4] = 0;
  alias fx3 = fy3[3:0];
  wire [3:0] fx4, fy4;
  assign fx4 = fv;
  both u_both (
      .a(fx4),
      .b(fy4)
  );

  // A net joined to bits of itself
  wire [3:0] self;
  logic [1:0] sv = 2'b10;
  alias self[3:2] = self[1:0];
  assign self[1:0] = sv;

  logic [3:0] wa = 3;
  logic [3:0] wb;
  whole u_whole (
      .a(wa),
      .b(wb)
  );

  initial begin
    #1;
    `checkb(fx1, 4'h3);
    `checkb(fy1, 4'h3);
    `checkb(fx2, 4'h3);
    `checkb(fy3, 8'h3);
    `checkb(fy4, 4'h3);
    `checkb(wb, 4'h3);
    `checkb(self, 4'b1010);
    #1;
    force fy1 = 4'hc;
    force fx2 = 4'hc;
    force fy4 = 4'hc;
    #1;
    wa = 9;
    #1;
    `checkb(self, 4'b1010);
    `checkb(fx1, 4'hc);
    `checkb(fy1, 4'hc);
    `checkb(fx2, 4'hc);
    `checkb(fy2, 4'hc);
    `checkb(fx3, 4'h3);
    `checkb(fy3, 8'h3);
    `checkb(fx4, 4'hc);
    `checkb(fy4, 4'hc);
    `checkb(wb, 4'h9);
    release fy1;
    release fy4;
    #1;
    `checkb(fx1, 4'h3);
    `checkb(fy1, 4'h3);
    `checkb(fx3, 4'h3);
    `checkb(fy4, 4'h3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
