// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The slice size of a stream may be a constant wider than 32 bits

module forker;
  int x = 0;
  int y;
  always @* begin
    fork
      y = x + 3;
    join_none
  end
endmodule

module constant;
  bit clk = 0;
  bit [3:0] b = 9;
  bit [35:0] arr[2:5];
  bit [10:0] r = 0;
  forker forker_i ();
  always @(posedge clk) begin
    for (int i = 2; i <= 5; ++i) arr[i] = 36'($signed(b)) + 36'(i);
    r = {<<64'd5{arr[3][35:25]}};
  end
  initial begin
    #1 clk = 1;
    #1 `checkh(r, 11'h7ff);
  end
endmodule

module sized #(
    parameter longint SIZE = 8
) (
    input logic [30:0] i,
    output logic [30:0] o
);
  assign o = {<<SIZE{i}};
endmodule

module t;
  localparam longint L5 = 5;
  localparam longint L8 = 8;
  localparam bit signed [70:0] W5 = 5;
  localparam bit [127:0] W8 = 8;

  int cyc = 0;
  bit [98:0] crc = 99'h5_aef0_c8dd_70a4_4971_2345_6789;
  always #10 begin
    crc <= {crc[97:0], crc[98] ^ crc[51] ^ crc[3] ^ crc[0]};
    cyc <= cyc + 1;
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  constant constant_i ();

  // Test: as the source, of up to 32, up to 64 and more bits
  always @(crc) begin
    automatic bit [10:0] i11 = crc[10:0];
    automatic bit [62:0] i63 = crc[62:0];
    automatic bit [10:0] o11;
    automatic bit [62:0] o63;
    automatic bit [98:0] o99;
    automatic bit [98:0] e99;
    o11 = {<<L5{i11}};
    `checkh(o11, {i11[4:0], i11[9:5], i11[10]});
    o11 = {<<W5{i11}};
    `checkh(o11, {i11[4:0], i11[9:5], i11[10]});
    o11 = {<<33'd5{i11}};
    `checkh(o11, {i11[4:0], i11[9:5], i11[10]});
    o63 = {<<L5{i63}};
    `checkh(o63[62:48], {i63[4:0], i63[9:5], i63[14:10]});
    `checkh(o63[7:0], {i63[59:55], i63[62:60]});
    o63 = {<<64'd8{i63}};
    `checkh(o63[62:47], {i63[7:0], i63[15:8]});
    `checkh(o63[14:0], {i63[55:48], i63[62:56]});
    for (int i = 0; i < 95; i += 5) e99[94-i+:5] = crc[i+:5];
    e99[3:0] = crc[98:95];
    o99 = {<<L5{crc}};
    `checkh(o99, e99);
    o99 = {<<W5{crc}};
    `checkh(o99, e99);
  end

  // Test: at least the size of the value, so one slice, and '>>', which does not reorder
  always @(crc) begin
    automatic bit [30:0] i31 = crc[30:0];
    automatic bit [30:0] o31;
    automatic bit [98:0] o99;
    o31 = {<<64'd100{i31}};
    `checkh(o31, i31);
    o31 = {<<64'hffff_ffff{i31}};
    `checkh(o31, i31);
    o31 = {>>L5{i31}};
    `checkh(o31, i31);
    o99 = {>>W5{crc}};
    `checkh(o99, crc);
  end

  // Test: as the target
  always @(crc) begin
    automatic bit [30:0] i31 = crc[30:0];
    automatic bit [30:0] o31;
    automatic bit [2:0] left;
    automatic bit [27:0] right;
    {<<L8{o31}} = i31;
    `checkh(o31, {i31[6:0], i31[14:7], i31[22:15], i31[30:23]});
    {<<W8{left, right}} = i31;
    `checkh({left, right}, {i31[6:0], i31[14:7], i31[22:15], i31[30:23]});
    {>>L8{left, right}} = i31;
    `checkh({left, right}, i31);
  end

  // Test: of and into arrays
  always @(crc) begin
    automatic bit [31:0] i32 = crc[31:0];
    automatic bit [31:0] o32;
    automatic byte q[$];
    automatic byte d[];
    automatic byte a[4];
    q = {<<L8{i32}};
    `checkh(q.size(), 4);
    `checkh({q[0], q[1], q[2], q[3]}, {i32[7:0], i32[15:8], i32[23:16], i32[31:24]});
    o32 = {<<W8{q}};
    `checkh(o32, i32);
    {<<L8{q}} = ~i32;
    `checkh({q[0], q[1], q[2], q[3]}, ~{i32[7:0], i32[15:8], i32[23:16], i32[31:24]});
    d = {<<W8{i32}};
    `checkh(d.size(), 4);
    `checkh({d[0], d[1], d[2], d[3]}, {i32[7:0], i32[15:8], i32[23:16], i32[31:24]});
    o32 = {<<L8{d}};
    `checkh(o32, i32);
    a = {<<W8{i32}};
    `checkh({a[0], a[1], a[2], a[3]}, {i32[7:0], i32[15:8], i32[23:16], i32[31:24]});
    o32 = {<<L8{a}};
    `checkh(o32, i32);
  end

  // Test: in a cast and in another stream
  always @(crc) begin
    automatic bit [30:0] i31 = crc[30:0];
    automatic bit [30:0] o31;
    `checkh(31'({<<L8{i31}}), {i31[7:0], i31[15:8], i31[23:16], i31[30:24]});
    o31 = {<<W8{{<<L8{i31}}}};
    `checkh(o31, {i31[16], i31[30:24], i31[8], i31[23:17], i31[0], i31[15:9], i31[7:1]});
  end

  // Test: as a module parameter, in a continuous and a nonblocking assignment
  logic [30:0] o4;
  logic [30:0] o16;
  sized #(4) sized4_i (
      .i(crc[30:0]),
      .o(o4)
  );
  sized #(16) sized16_i (
      .i(crc[30:0]),
      .o(o16)
  );
  bit [30:0] nba;
  always @(crc) begin
    nba <= {<<L8{crc[30:0]}};
    #1;
    `checkh(nba, {crc[7:0], crc[15:8], crc[23:16], crc[30:24]});
    `checkh(o4[30:23], {crc[3:0], crc[7:4]});
    `checkh(o4[2:0], crc[30:28]);
    `checkh(o16, {crc[15:0], crc[30:16]});
  end
endmodule
