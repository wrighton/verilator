// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Streams into and out of queues and dynamic arrays of unpacked structures and arrays, members
// in declaration order (IEEE 1800-2023 11.4.14)

module t;
  typedef struct {
    logic [3:0] a;
    logic [3:0] b;
  } s8_t;
  typedef struct {
    logic [2:0] x;
    s8_t s;
    logic [1:0] y[2];
  } n_t;
  typedef struct {
    logic [69:0] w;
    logic [1:0] t;
  } w_t;
  typedef s8_t s82_t[2];
  typedef logic [7:0] b2_t[2];

  initial begin
    begin
      // Queue and dynamic array of a structure, both stream directions
      s8_t q8[$];
      s8_t d8[];
      b2_t qb[$];
      logic [31:0] v32;
      v32 = 32'h1234_5678;
      q8 = {>>{v32}};
      `checkh(q8.size(), 4);
      `checkh(q8[0].a, 4'h1);
      `checkh(q8[0].b, 4'h2);
      `checkh(q8[3].b, 4'h8);
      d8 = {<<8{v32}};
      `checkh(d8.size(), 4);
      `checkh(d8[0].a, 4'h7);
      `checkh(d8[3].b, 4'h2);
      q8[1].b = 4'hf;
      v32 = {>>{q8}};
      `checkh(v32, 32'h123f_5678);
      v32 = {<<8{q8}};
      `checkh(v32, 32'h7856_3f12);
      // A stream target, resized to the whole elements of its source
      {>>{q8}} = 16'habcd;
      `checkh(q8.size(), 2);
      `checkh(q8[0].b, 4'hb);
      `checkh(q8[1].a, 4'hc);
      `checkh(q8[1].b, 4'hd);
      // Constants
      q8 = {>>{16'hbeef}};
      `checkh(q8.size(), 2);
      `checkh(q8[1].a, 4'he);
      qb = {>>{32'h1122_3344}};
      `checkh(qb.size(), 2);
      `checkh(qb[0][1], 8'h22);
      `checkh(qb[1][0], 8'h33);
    end

    begin
      // A queue of queues, here of one element
      byte qq[$][$];
      qq = {>>{8'h5a}};
      `checkh(qq.size(), 1);
      `checkh(qq[0].size(), 1);
      `checkh(qq[0][0], 8'h5a);
    end

    begin
      // Nested structure and array members
      n_t qn[$];
      logic [44:0] v45;
      v45 = {15'h7fff, 15'h1234, 15'h0abc};
      qn = {>>{v45}};
      `checkh(qn.size(), 3);
      `checkh(qn[0].x, 3'h7);
      `checkh(qn[1].x, 3'h1);
      `checkh(qn[1].s.a, 4'h2);
      `checkh(qn[1].s.b, 4'h3);
      `checkh(qn[1].y[0], 2'h1);
      `checkh(qn[1].y[1], 2'h0);
      `checkh(qn[2].s.a, 4'ha);
      `checkh(qn[2].y[0], 2'h3);
      qn[2].y[1] = 2'h2;
      v45 = {>>{qn}};
      `checkh(v45, {15'h7fff, 15'h1234, 15'h0abe});
    end

    begin
      // A member of more than 64 bits
      w_t qw[$];
      logic [143:0] v144;
      v144 = {72'h12_3456_789a_bcde_f012, 72'hfe_dcba_9876_5432_10ff};
      qw = {>>{v144}};
      `checkh(qw.size(), 2);
      `checkh(qw[0].w, v144[143:74]);
      `checkh(qw[0].t, v144[73:72]);
      `checkh(qw[1].w, v144[71:2]);
      `checkh(qw[1].t, 2'h3);
      qw[0].t = ~qw[0].t;
      v144 = {<<72{qw}};
      `checkh(v144[143:72], {qw[1].w, qw[1].t});
      `checkh(v144[71:0], {qw[0].w, qw[0].t});
    end

    begin
      // Arrays of a structure
      s82_t qa[$];
      logic [31:0] v32;
      qa = {>>{32'h1234_5678}};
      `checkh(qa.size(), 2);
      `checkh(qa[0][1].a, 4'h3);
      `checkh(qa[1][0].b, 4'h6);
      qa[1][1].a = 4'h0;
      v32 = {>>{qa}};
      `checkh(v32, 32'h1234_5608);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
