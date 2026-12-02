// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%b exp='b%b\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A wired net driven by input ports: a z of a port's connection takes no part in its value
// (IEEE 1800-2023 6.6.3, Tables 6-3 and 6-4)

module t_wire_net_input_z_and (
    input wire [1:0] a,
    input wire [1:0] b
);
  wand [1:0] v;
  assign v = a;
  assign v = b;
endmodule

module t_wire_net_input_z_triand (
    input wire [1:0] a,
    input wire [1:0] b
);
  triand [1:0] v;
  assign v = a;
  assign v = b;
endmodule

module t_wire_net_input_z_inout (
    inout wire [1:0] a,
    input wire [1:0] b
);
  wand [1:0] v;
  assign v = a;
  assign v = b;
endmodule

module t_wire_net_input_z_or (
    input wire [1:0] a,
    input wire [1:0] b
);
  wor [1:0] v;
  assign v = a;
  assign v = b;
endmodule

module t;
  logic eb = 0;
  wire [1:0] na = 2'b01;
  wire [1:0] nb = eb ? 2'b11 : 2'bzz;
  wire [1:0] nz = eb ? 2'b10 : 2'bzz;
  wire [1:0] nio = eb ? 2'b01 : 2'bzz;

  t_wire_net_input_z_and u_and (
      .a(na),
      .b(nb)
  );
  // Driven by values only: the and of both
  t_wire_net_input_z_and u_and_driven (
      .a(2'b01),
      .b(2'b11)
  );
  t_wire_net_input_z_triand u_triand (
      .a(na),
      .b(nb)
  );
  // Both z: the net is z
  t_wire_net_input_z_and u_and_both (
      .a(nz),
      .b(nb)
  );
  // An inout port's z takes no part either
  t_wire_net_input_z_inout u_inout (
      .a(nio),
      .b(2'b11)
  );
  t_wire_net_input_z_or u_or (
      .a(na),
      .b(nb)
  );

  initial begin
    #1;
    `checkb(u_and.v, 2'b01);
    `checkb(u_and_driven.v, 2'b01);
    `checkb(u_triand.v, 2'b01);
    `checkb(u_and_both.v, 2'bzz);
    `checkb(u_inout.v, 2'b11);
    `checkb(u_or.v, 2'b01);
    eb = 1;
    #1;
    `checkb(u_and.v, 2'b01);
    `checkb(u_and_driven.v, 2'b01);
    `checkb(u_triand.v, 2'b01);
    `checkb(u_and_both.v, 2'b10);
    `checkb(u_inout.v, 2'b01);
    `checkb(u_or.v, 2'b11);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
