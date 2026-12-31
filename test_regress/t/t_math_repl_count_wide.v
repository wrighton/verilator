// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The count of a replication may be a constant wider than 32 bits

module repl #(
    parameter longint COUNT = 1
) (
    input logic [2:0] i,
    output logic [3*COUNT-1:0] o
);
  assign o = {COUNT{i}};
endmodule

module t;
  int cyc = 0;
  bit [95:0] crc = 96'h5aef_0c8d_d70a_4497_1234_5678;
  always #10 begin
    crc <= {crc[94:0], crc[95] ^ crc[51] ^ crc[3] ^ crc[0]};
    cyc <= cyc + 1;
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Test: counts of up to 64 bits, with a result of up to 32, up to 64 and more bits
  always @(crc) begin
    localparam longint Longint3 = 3;
    localparam longint Longint6 = 6;
    automatic bit [2:0] a = crc[2:0];
    automatic bit [16:0] b = crc[16:0];
    automatic bit [32:0] c = crc[32:0];
    automatic bit [8:0] r9;
    automatic bit [50:0] r51;
    automatic bit [98:0] r99;
    r9 = {Longint3{a}};
    `checkh(r9, {a, a, a});
    r9 = {(Longint6 / 2) {a}};
    `checkh(r9, {a, a, a});
    r9 = {33'd3{a}};
    `checkh(r9, {a, a, a});
    r51 = {Longint3{b}};
    `checkh(r51, {b, b, b});
    r99 = {64'd3{c}};
    `checkh(r99, {c, c, c});
  end

  // Test: counts of more than 64 bits
  always @(crc) begin
    localparam bit signed [70:0] Wide3 = 3;
    localparam bit [127:0] Wide1 = 1;
    automatic bit [2:0] a = crc[2:0];
    automatic bit [32:0] c = crc[32:0];
    automatic bit [8:0] r9;
    automatic bit [98:0] r99;
    r9 = {Wide3{a}};
    `checkh(r9, {a, a, a});
    r9 = 9'({Wide1{a}});
    `checkh(r9, {6'b0, a});
    r99 = {Wide3{c}};
    `checkh(r99, {c, c, c});
  end

  // Test: no copies, in a concatenation
  always @(crc) begin
    localparam longint Longint0 = 0;
    localparam bit [70:0] Wide0 = 0;
    automatic bit [2:0] a = crc[2:0];
    automatic bit [16:0] b = crc[16:0];
    automatic bit [16:0] r17;
    r17 = {{Longint0{a}}, b};
    `checkh(r17, b);
    r17 = {b, {Wide0{a}}};
    `checkh(r17, b);
  end

  // Test: in other replications and as a module parameter
  logic [14:0] o5;
  repl #(5) repl_i (
      .i(crc[2:0]),
      .o(o5)
  );
  always @(crc) begin
    localparam longint Longint2 = 2;
    automatic bit [2:0] a = crc[2:0];
    automatic bit [11:0] r12;
    r12 = {Longint2{{Longint2{a}}}};
    `checkh(r12, {a, a, a, a});
    #1;
    `checkh(o5, {a, a, a, a, a});
  end
endmodule
