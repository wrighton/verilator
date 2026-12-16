// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// IEEE 1800-2023 11.4.14.3: the source of a stream target may be any bit-stream type
module t;
  class C;
    bit [3:0] x;
  endclass
  typedef bit [3:0] pair_t[2];

  typedef bit [3:0] aa_t[int];
  initial begin
    aa_t aa;
    bit [7:0] u;
    aa[1] = 4'h2;
    aa[0] = 4'h1;
    {>>{u}} = aa;
  end

  initial begin
    bit [3:0] wa[*];
    bit [3:0] a;
    bit [3:0] b;
    wa[0] = 4'h1;
    wa[1] = 4'h2;
    {<<{a, b}} = wa;
  end

  initial begin
    bit [3:0] aa[int];
    bit [3:0] q[$];
    aa[0] = 4'h1;
    {>>{q}} = aa;
  end

  initial begin
    C ca[];
    bit [3:0] u;
    ca = new[1];
    ca[0] = new;
    {>>{u}} = ca;
  end

  initial begin
    C c;
    bit [3:0] u;
    c = new;
    {>>{u}} = c;
  end

  initial begin
    string s;
    bit [7:0] u;
    s = "A";
    {>>{u}} = s;
  end

  typedef struct {
    bit [3:0] a;
    bit [3:0] d[];
  } dyn_t;
  initial begin
    dyn_t ds;
    bit [3:0] u;
    {>>{u}} = ds;
  end

  typedef struct {
    bit [3:0] a;
    C c;
  } cls_t;
  initial begin
    cls_t cs;
    bit [3:0] u;
    {>>{u}} = cs;
  end

  initial begin
    pair_t pq[$];
    bit [7:0] u;
    pq.push_back('{4'h1, 4'h2});
    {>>{u}} = pq;
  end

  initial begin
    pair_t pd[];
    bit [7:0] u;
    pd = new[1];
    {>>{u}} = pd;
  end

  initial begin
    bit [3:0] qq[$][$];
    bit [3:0] u;
    qq.push_back('{4'h1});
    {>>{u}} = qq;
  end

  initial begin
    bit [3:0] fq[2][$];
    bit [7:0] u;
    fq[0].push_back(4'h1);
    fq[1].push_back(4'h2);
    {>>{u}} = fq;
  end

  initial begin
    string sq[$];
    bit [7:0] u;
    sq.push_back("A");
    {>>{u}} = sq;
  end

  initial begin
    string sa[2];
    bit [15:0] u;
    sa = '{"A", "B"};
    {>>{u}} = sa;
  end
endmodule
