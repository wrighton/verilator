// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef int AI3[1:3];
  typedef int r22_t[2][2];
  typedef int qr_t[$][2];
  typedef int r2_t[2];
  typedef int iq_t[$];
  typedef int da_t[];
  typedef enum bit [2:0] {EA = 3'd1} e_t;
  AI3 A3;
  logic [31:0] A9_logic[1:9];
  logic [31:0] lq[$];
  shortint sq[$];
  int f2[2];
  e_t es[1];
  int idst[2];
  r22_t fe2[2];
  qr_t fq2[2];
  qr_t fq3[2];
  r2_t fr2[2];
  iq_t fq[2];
  da_t fd[2];
  int vo[$][2];
  int vod[][2];
  int vq2[2][2];
  int dq2[][2];
  int iq[$];
  int id[];
  int fa[2];

  initial begin
    // Arrays of integral elements of another type, which are assignment compatible
    A9_logic = {A3, 4, 5, A3, 6};
    A9_logic = {lq, A3};
    f2 = {sq};
    idst = {es, 1};
    // Arrays assignable to an element that is an array: of more than one dimension, or
    // fixed-size for an element that is a queue or dynamic array, or the other way round
    fe2 = {vo, vo};
    fe2 = {vod, vod};
    fq2 = {vq2, vq2};
    fq3 = {dq2, dq2};
    fr2 = {iq, iq};
    fr2 = {id, id};
    fq = {fa, fa};
    fd = {fa, fa};
  end

  initial begin
    iq_t qa[3];
    iq_t qq[$];
    int d[];
    // A dynamic array as an element, beside a queue of the elements
    qa = {qq, d};
  end
endmodule
