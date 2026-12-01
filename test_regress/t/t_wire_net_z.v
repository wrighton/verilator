// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%b exp='b%b\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A z driver of a wired net takes no part in its value (IEEE 1800-2023 6.6.3, Tables 6-3 and
// 6-4)

module t_wire_net_z_sub (
    input logic en,
    input logic [6:0] d,
    output wire [6:0] o
);
  assign o = en ? d : 7'bz;
endmodule

module t;
  logic en_a = 0;
  logic en_b = 0;
  localparam logic [6:0] A = 7'b0101101;
  localparam logic [6:0] B = 7'b1100110;

  wand [6:0] and_one;
  assign and_one = '1;
  assign and_one = en_a ? A : 7'bz;
  triand [6:0] triand_one;
  assign triand_one = '1;
  assign triand_one = en_a ? A : 7'bz;
  wor [6:0] or_zero;
  assign or_zero = '0;
  assign or_zero = en_a ? A : 7'bz;
  trior [6:0] trior_zero;
  assign trior_zero = '0;
  assign trior_zero = en_a ? A : 7'bz;
  // Both drivers z, the net is z
  wand [6:0] and_both;
  assign and_both = en_a ? A : 7'bz;
  assign and_both = en_b ? B : 7'bz;
  wor [6:0] or_both;
  assign or_both = en_a ? A : 7'bz;
  assign or_both = en_b ? B : 7'bz;
  // A driver of part of the net drives z on its other bits
  wand [6:0] and_part;
  assign and_part[3:0] = en_a ? A[3:0] : 4'bz;
  assign and_part[6:4] = 3'b101;
  wor [6:0] or_part;
  assign or_part[6:3] = en_b ? B[6:3] : 4'bz;
  assign or_part[2:0] = 3'b010;
  // A z driver through another net
  wire [6:0] a_net = en_a ? A : 7'bz;
  wand [6:0] and_net;
  assign and_net = '1;
  assign and_net = a_net;
  wor [6:0] or_net;
  assign or_net = a_net;
  assign or_net[6:4] = en_b ? B[6:4] : 3'bz;
  // Driven through output ports
  wand [6:0] and_ports;
  t_wire_net_z_sub u_and_a (
      .en(en_a),
      .d(A),
      .o(and_ports)
  );
  t_wire_net_z_sub u_and_b (
      .en(en_b),
      .d(B),
      .o(and_ports)
  );

  initial begin
    #1;
    `checkb(and_one, 7'b1111111);
    `checkb(triand_one, 7'b1111111);
    `checkb(or_zero, 7'b0000000);
    `checkb(trior_zero, 7'b0000000);
    `checkb(and_both, 7'bz);
    `checkb(or_both, 7'bz);
    `checkb(and_ports, 7'bz);
    `checkb(and_part, 7'b101zzzz);
    `checkb(or_part, 7'bzzzz010);
    `checkb(and_net, 7'b1111111);
    `checkb(or_net, 7'bz);
    en_a = 1;
    #1;
    `checkb(and_one, A);
    `checkb(triand_one, A);
    `checkb(or_zero, A);
    `checkb(trior_zero, A);
    `checkb(and_both, A);
    `checkb(or_both, A);
    `checkb(and_ports, A);
    `checkb(and_part, {3'b101, A[3:0]});
    `checkb(and_net, A);
    `checkb(or_net, A);
    en_b = 1;
    #1;
    `checkb(and_both, A & B);
    `checkb(or_both, A | B);
    `checkb(and_ports, A & B);
    `checkb(or_part, {B[6:3], 3'b010});
    `checkb(or_net, A | {B[6:4], 4'b0});
    en_a = 0;
    #1;
    `checkb(and_both, B);
    `checkb(or_both, B);
    `checkb(and_ports, B);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
