// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef struct {
    int a;
    int b;
  } s_t;

  int q[$];
  int md[2][3];
  s_t s;
  s_t sa[2];
  typedef bit [7:0] pair_t[2];
  pair_t pq[$];
  bit [7:0] a2[2];
  s_t sq[$];
  byte unsigned qq[$][$];
  bit [7:0] d8[];
  bit [7:0] q8[$];
  bit [31:0] p32;

  initial begin
    md = {>>{q}};
    s = {>>{q}};
    sa = {<<8{q}};
    // A source of unpacked elements
    a2 = {>>{pq}};
    // Queues or dynamic arrays of unpacked or dynamically sized elements, read or written
    d8 = {>>{pq}};
    q8 = {<<8{sq}};
    p32 = {>>{qq}};
    pq = {>>{p32}};
    {>>{sq}} = p32;
  end
endmodule
