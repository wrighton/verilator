// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The source of a stream target of an unpacked or dynamically sized operand is
// self-determined, so an operator sized by its context has the width of its operands
// (IEEE 1800-2023 11.6.1, 11.4.14.3)
module t;
  typedef bit [15:0] half_t;

  // A queue takes all bits of the source
  initial begin
    automatic byte a = 8'hb4;
    automatic byte b = 8'h78;
    automatic byte c = 8'h80;
    automatic byte q[$];
    {>>{q}} = a & b;
    `checkd(q.size(), 1);
    `checkh(q[0], 8'h30);
    {>>{q}} = $signed(c) >>> 1;
    `checkd(q.size(), 1);
    `checkh(q[0], 8'hc0);
    // An unsized operand has 32 bits (IEEE 1800-2023 5.7.1)
    {<<8{q}} = a + 1;
    `checkd(q.size(), 4);
    `checkh(q[0], 8'hb5);
    `checkh(q[1], 8'hff);
    `checkh(q[3], 8'hff);
  end

  // A dynamic array, of elements of an odd width too
  initial begin
    automatic bit [15:0] a16 = 16'h1234;
    automatic bit [15:0] b16 = 16'hff0f;
    automatic bit s = 1'b0;
    automatic bit [20:0] p21 = 21'h1fabcd;
    automatic bit [20:0] m21 = 21'h00f00f;
    automatic byte d[];
    automatic bit [6:0] d7[];
    {>>{d}} = ~a16;
    `checkd(d.size(), 2);
    `checkh(d[0], 8'hed);
    `checkh(d[1], 8'hcb);
    {>>{d}} = s ? a16 : b16;
    `checkd(d.size(), 2);
    `checkh(d[0], 8'hff);
    `checkh(d[1], 8'h0f);
    {>>{d7}} = p21 ^ m21;
    `checkd(d7.size(), 3);
    `checkh(d7[0], 7'h7d);
    `checkh(d7[1], 7'h37);
    `checkh(d7[2], 7'h42);
  end

  // A source of a typedef'd type
  initial begin
    automatic half_t h1 = 16'h1234;
    automatic half_t h2 = 16'hff0f;
    automatic byte q[$];
    {>>{q}} = h1;
    `checkd(q.size(), 2);
    `checkh(q[0], 8'h12);
    `checkh(q[1], 8'h34);
    {>>{q}} = h1 | h2;
    `checkd(q.size(), 2);
    `checkh(q[0], 8'hff);
    `checkh(q[1], 8'h3f);
  end

  // A fixed-size array takes the leftmost bits of a wider source
  initial begin
    automatic bit [15:0] a16 = 16'h1234;
    automatic bit [15:0] b16 = 16'hff0f;
    automatic bit [31:0] w32 = 32'h1234_5678;
    automatic byte f[2];
    {>>{f}} = a16 & b16;
    `checkh(f[0], 8'h12);
    `checkh(f[1], 8'h04);
    {<<8{f}} = a16 & b16;
    `checkh(f[0], 8'h04);
    `checkh(f[1], 8'h12);
    {>>{f}} = w32 + 1;
    `checkh(f[0], 8'h12);
    `checkh(f[1], 8'h34);
    {>>{f}} = {b16, a16} | 32'h0;
    `checkh(f[0], 8'hff);
    `checkh(f[1], 8'h0f);
  end

  // Also as the target of a nonblocking or a delayed assignment, or in a process that waits
  byte nq[$];
  bit [6:0] nq7[$];
  initial begin
    automatic byte a = 8'hb4;
    automatic byte b = 8'h78;
    automatic bit [20:0] p21 = 21'h1fabcd;
    automatic bit [20:0] m21 = 21'h00f00f;
    {>>{nq}} <= a & b;
    #1;
    `checkd(nq.size(), 1);
    `checkh(nq[0], 8'h30);
    {>>{nq}} = #1 a | b;
    `checkd(nq.size(), 1);
    `checkh(nq[0], 8'hfc);
    {<<7{nq7}} = p21 + m21;
    `checkd(nq7.size(), 3);
    `checkh(nq7[0], 7'h5c);
    `checkh(nq7[1], 7'h37);
    `checkh(nq7[2], 7'h02);
  end

  // And of a continuous assignment
  bit [15:0] ca16 = 16'h1234;
  bit [15:0] cb16 = 16'hff0f;
  byte cf[2];
  assign {>>{cf}} = ca16 & cb16;
  initial begin
    #1;
    `checkh(cf[0], 8'h12);
    `checkh(cf[1], 8'h04);
  end

  initial begin
    #3;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
