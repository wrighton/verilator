// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A stream target whose source reads variables of the target reads them all before writing any
// (IEEE 1800-2023 10.4.1, 11.4.14.3)
module t;
  typedef struct {
    byte x;
    byte y;
  } st;
  st s;
  byte v[2];

  initial begin
    s = '{8'h10, 8'h11};
    {>>{s}} = {s.y, s.x};
    `checkh(s.x, 8'h11);
    `checkh(s.y, 8'h10);
    v = '{8'h10, 8'h11};
    {>>{v}} = {v[1], v[0]};
    `checkh(v[0], 8'h11);
    `checkh(v[1], 8'h10);
    // Also through a hierarchical reference
    s = '{8'h10, 8'h11};
    {>>{s}} = {t.s.y, t.s.x};
    `checkh(s.x, 8'h11);
    `checkh(s.y, 8'h10);
  end

  // Variables of a target of several operands, also through a hierarchical reference
  byte a;
  byte b;
  initial begin
    #1;
    a = 8'h01;
    b = 8'h02;
    {>>{a, b}} = {t.b, t.a};
    `checkh(a, 8'h02);
    `checkh(b, 8'h01);
    {a, b} = {t.b, t.a};
    `checkh(a, 8'h01);
    `checkh(b, 8'h02);
    // Also through a stream nested in the target
    {>>{{>>{a}}, b}} = {b, a};
    `checkh(a, 8'h02);
    `checkh(b, 8'h01);
  end

  // Also of members, and of parts of elements
  initial begin
    st m;
    bit [7:0] pa[2];
    bit [3:0] px;
    #1;
    m = '{8'h10, 8'h11};
    {>>{m.x, m.y}} = {m.y, m.x};
    `checkh(m.x, 8'h11);
    `checkh(m.y, 8'h10);
    pa = '{8'h12, 8'h34};
    px = 4'h5;
    {>>{pa[0][3:0], px}} = {px, pa[0][3:0]};
    `checkh(pa[0], 8'h15);
    `checkh(px, 4'h2);
  end

  // A variable selected by an index is written, not the variables of the index, even if a stream
  initial begin
    byte w[4];
    bit [1:0] i;
    #1;
    w = '{8'h11, 8'h22, 8'h33, 8'h44};
    i = 2'b10;
    {>>{w[0], w[2'({<<{i}})]}} = {w[1], w[0]};
    `checkh(w[0], 8'h22);
    `checkh(w[1], 8'h11);
  end

  // Members of an object may be read through another handle to it
  class Cls;
    byte p;
    byte q;
  endclass
  initial begin
    Cls x;
    Cls y;
    #1;
    x = new;
    y = x;
    x.p = 8'h01;
    x.q = 8'h02;
    {>>{x.p, x.q}} = {y.q, y.p};
    `checkh(x.p, 8'h02);
    `checkh(x.q, 8'h01);
    // Also of a concatenation target
    {x.p, x.q} = {y.q, y.p};
    `checkh(x.p, 8'h01);
    `checkh(x.q, 8'h02);
  end

  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
