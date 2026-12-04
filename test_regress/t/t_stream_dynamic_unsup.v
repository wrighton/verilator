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
    pq = {>>{p32}};
    {>>{sq}} = p32;
  end

  // A stream argument of a formal of a structure or array type with a dynamically sized part
  typedef struct {
    byte unsigned aa;
    byte unsigned q[$];
  } dyn_t;
  task automatic in_dyn(input dyn_t v);
  endtask
  task automatic out_dyn(output dyn_t v);
  endtask
  task automatic inout_dyn(inout dyn_t v);
  endtask
  task automatic out_dyn_arr(output dyn_t v[2]);
  endtask
  initial begin
    bit [15:0] p16;
    in_dyn({>>{p16}});
    out_dyn({>>{p16}});
    inout_dyn({<<8{p16}});
    out_dyn_arr({>>{p16}});
  end
endmodule
