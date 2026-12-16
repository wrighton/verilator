// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Braces as an unpacked array concatenation item give their standard equivalent
// (IEEE 1800-2023 10.10.3)

class ClsB;
  int x;
endclass

class ClsD extends ClsB;
endclass

module t;
  typedef int iq_t[$];
  int q[$];
  int r[$];
  int rs[$];
  int d[];
  int ds[];
  iq_t iqq[$];
  iq_t iqqs[$];
  iq_t idq[];
  iq_t idqs[];
  iq_t qq[$];
  iq_t a2;
  int fd[3:1];
  int fa[2];
  int aa[int];
  typedef int pa2_t[2];
  typedef int da_t[];
  pa2_t fe[$];
  da_t de[];
  logic [63:0] a64;
  typedef int p2[1:0];
  typedef int qt[$];
  p2 m[3:2];
  p2 x;
  p2 pq[$];
  p2 pqs[$];
  p2 pd[];
  p2 pds[];
  da_t dm[2];
  da_t dq[$];
  da_t dqs[$];
  iq_t xq;
  logic [7:0] c8;
  int tv[$];
  qt tq;
  bit sel;
  int calls;
  // Nested braces initializing an array of arrays, and their standard form
  int m23[2][3] = {{1, 2, 3}, {4, 5, 6}};
  localparam int LM23[2][3] = {{1, 2, 3}, {4, 5, 6}};
  int m23s[2][3] = '{'{1, 2, 3}, '{4, 5, 6}};

  // Standard equivalents of braces and patterns as conditional operands, evaluated only if
  // selected (IEEE 1800-2023 11.4.11)
  function automatic qt pair12();
    return {32'd1, 32'd2};
  endfunction
  function automatic qt pair12Counted();
    ++calls;
    return {32'd1, 32'd2};
  endfunction
  function automatic qt pattern89();
    return '{8, 9};
  endfunction

  initial begin
    q = '{7, 8};
    // Braces of an array: its items as items of the outer concatenation
    r = {{q}, 2};
    rs = {q, 2};
    `checkd(r.size(), 3);
    `checkd(rs.size(), 3);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    `checkd(r[0], 7);
    `checkd(r[1], 8);
    `checkd(r[2], 2);
    r = {2, {q}, 3};
    rs = {2, q, 3};
    `checkd(r.size(), 4);
    `checkd(rs.size(), 4);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    `checkd(r[0], 2);
    `checkd(r[1], 7);
    `checkd(r[2], 8);
    `checkd(r[3], 3);
    d = {{q}, 2};
    ds = {q, 2};
    `checkd(d.size(), 3);
    `checkd(ds.size(), 3);
    foreach (ds[i]) `checkd(d[i], ds[i]);
    `checkd(d[0], 7);
    `checkd(d[2], 2);
    d = {2, {q}, 3};
    ds = {2, q, 3};
    `checkd(d.size(), 4);
    `checkd(ds.size(), 4);
    foreach (ds[i]) `checkd(d[i], ds[i]);
    `checkd(d[1], 7);
    `checkd(d[3], 3);
    // Braces for elements that are arrays: an assignment pattern
    iqq = {{4, 5, 6}, {7}};
    iqqs = '{{4, 5, 6}, {7}};
    `checkd(iqq.size(), 2);
    `checkd(iqqs.size(), 2);
    foreach (iqqs[i]) begin
      `checkd(iqq[i].size(), iqqs[i].size());
      foreach (iqqs[i][j]) `checkd(iqq[i][j], iqqs[i][j]);
    end
    `checkd(iqq[0].size(), 3);
    `checkd(iqq[0][0], 4);
    `checkd(iqq[0][2], 6);
    `checkd(iqq[1].size(), 1);
    `checkd(iqq[1][0], 7);
    idq = {{4, 5, 6}, {7}};
    idqs = '{{4, 5, 6}, {7}};
    `checkd(idq.size(), 2);
    `checkd(idqs.size(), 2);
    foreach (idqs[i]) begin
      `checkd(idq[i].size(), idqs[i].size());
      foreach (idqs[i][j]) `checkd(idq[i][j], idqs[i][j]);
    end
    `checkd(idq[0][1], 5);
    `checkd(idq[1][0], 7);
    // Braces of an array for elements that are arrays: the array as one element
    iqq = {{q}};
    iqqs = {q};
    `checkd(iqq.size(), 1);
    `checkd(iqqs.size(), 1);
    `checkd(iqq[0].size(), 2);
    foreach (iqqs[0][j]) `checkd(iqq[0][j], iqqs[0][j]);
    `checkd(iqq[0][0], 7);
    `checkd(iqq[0][1], 8);
    idq = {{q}};
    idqs = {q};
    `checkd(idq.size(), 1);
    `checkd(idqs.size(), 1);
    `checkd(idq[0].size(), 2);
    `checkd(idq[0][1], 8);
    // Braces of an array and other items for elements that are arrays: one element
    a2 = '{11, 12};
    iqq = {{a2, 13}};
    iqqs = '{{a2, 13}};
    `checkd(iqq.size(), 1);
    `checkd(iqqs.size(), 1);
    `checkd(iqq[0].size(), 3);
    foreach (iqqs[0][j]) `checkd(iqq[0][j], iqqs[0][j]);
    `checkd(iqq[0][0], 11);
    `checkd(iqq[0][2], 13);
    // Braces of an array and other items
    r = {{q, 7}, 2};
    rs = {q, 7, 2};
    `checkd(r.size(), 4);
    `checkd(rs.size(), 4);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    `checkd(r[0], 7);
    `checkd(r[1], 8);
    `checkd(r[2], 7);
    `checkd(r[3], 2);
    d = {{q, 7}, 2};
    ds = {q, 7, 2};
    `checkd(d.size(), 4);
    `checkd(ds.size(), 4);
    foreach (ds[i]) `checkd(d[i], ds[i]);
    `checkd(d[3], 2);
    // An operand that widthing replaces, an element or an array
    qq = '{'{1, 2}, '{3}};
    iqq = {{qq[0]}, qq[1]};
    iqqs = {qq[0], qq[1]};
    `checkd(iqq.size(), 2);
    `checkd(iqqs.size(), 2);
    `checkd(iqq[0].size(), 2);
    `checkd(iqq[0][1], 2);
    `checkd(iqq[1][0], 3);
    r = {{q[0]}, 2};
    `checkd(r.size(), 2);
    `checkd(r[0], 7);
    `checkd(r[1], 2);
    a64 = 64'h1234_5678_9abc_def0;
    r = {{a64[31:0]}, 2};
    `checkd(r.size(), 2);
    `checkd(r[0], 32'h9abcdef0);
    r = {{a64[63:32]}, 2};
    `checkd(r.size(), 2);
    `checkd(r[0], 32'h12345678);
    r = {{q.size()}, 2};
    `checkd(r.size(), 2);
    `checkd(r[0], 2);
    // Nested braces of arrays, at any depth
    r = {{q, {q, {q, q}}}, 1};
    rs = {q, q, q, q, 1};
    `checkd(r.size(), 9);
    `checkd(rs.size(), 9);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    r = {{q, {q, {q, {q, q}}}}, 1};
    rs = {q, q, q, q, q, 1};
    `checkd(r.size(), 11);
    `checkd(rs.size(), 11);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    d = {{q, {q, {q, q}}}, 1};
    ds = {q, q, q, q, 1};
    `checkd(d.size(), 9);
    foreach (ds[i]) `checkd(d[i], ds[i]);
    r = {{{q}}, 2};
    rs = {q, 2};
    `checkd(r.size(), 3);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    d = {{{q}}, 2};
    ds = {q, 2};
    `checkd(d.size(), 3);
    foreach (ds[i]) `checkd(d[i], ds[i]);
    // Replicating an array once, as its braces
    r = {{1{q}}, 2};
    rs = {q, 2};
    `checkd(r.size(), 3);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    d = {{1{q}}, 2};
    ds = {q, 2};
    `checkd(d.size(), 3);
    foreach (ds[i]) `checkd(d[i], ds[i]);
    // Braces of a descending fixed-size array, of a fixed-size array and of an associative
    // array, in left-to-right order
    fd[3] = 1;
    fd[2] = 2;
    fd[1] = 3;
    r = {{fd}, 9};
    `checkd(r.size(), 4);
    `checkd(r[0], 1);
    `checkd(r[1], 2);
    `checkd(r[2], 3);
    `checkd(r[3], 9);
    fa = '{5, 6};
    r = {{fa}, 9};
    rs = {fa, 9};
    `checkd(r.size(), 3);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    aa[2] = 22;
    aa[1] = 11;
    r = {{aa}, 9};
    rs = {aa, 9};
    `checkd(r.size(), 3);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    `checkd(r[0], 11);
    `checkd(r[1], 22);
    // Braces forming the only element, of a fixed-size or dynamic array type
    fe = {{4, 5}};
    `checkd(fe.size(), 1);
    `checkd(fe[0][0], 4);
    `checkd(fe[0][1], 5);
    de = {{4, 5}};
    `checkd(de.size(), 1);
    `checkd(de[0].size(), 2);
    `checkd(de[0][0], 4);
    `checkd(de[0][1], 5);
    // Braces holding arrays of the elements, beside other items, spliced, also for elements
    // that are fixed-size or dynamic arrays
    m[3] = '{1, 2};
    m[2] = '{3, 4};
    x = '{5, 6};
    pq = {{m}, p2'{5, 6}};
    pqs = {m, p2'{5, 6}};
    `checkd(pq.size(), 3);
    foreach (pqs[i]) begin
      `checkd(pq[i][1], pqs[i][1]);
      `checkd(pq[i][0], pqs[i][0]);
    end
    `checkd(pq[0][1], 1);
    `checkd(pq[0][0], 2);
    `checkd(pq[2][0], 6);
    pd = {{m}, p2'{5, 6}};
    pds = {m, p2'{5, 6}};
    `checkd(pd.size(), 3);
    foreach (pds[i]) `checkd(pd[i][1], pds[i][1]);
    pq = {{m}, {m}};
    pqs = {m, m};
    `checkd(pq.size(), 4);
    foreach (pqs[i]) `checkd(pq[i][0], pqs[i][0]);
    pq = {{m, m}, x};
    pqs = {m, m, x};
    `checkd(pq.size(), 5);
    foreach (pqs[i]) `checkd(pq[i][1], pqs[i][1]);
    dm[0] = '{7};
    dm[1] = '{8, 9};
    dq = {{dm}, da_t'{5}};
    dqs = {dm, da_t'{5}};
    `checkd(dq.size(), 3);
    foreach (dqs[i]) begin
      `checkd(dq[i].size(), dqs[i].size());
      foreach (dqs[i][j]) `checkd(dq[i][j], dqs[i][j]);
    end
    qq = '{iq_t'{1, 2}, iq_t'{3}};
    xq = '{6};
    iqq = {{qq}, iq_t'{6}};
    iqqs = {qq, iq_t'{6}};
    `checkd(iqq.size(), 3);
    foreach (iqqs[i]) begin
      `checkd(iqq[i].size(), iqqs[i].size());
      foreach (iqqs[i][j]) `checkd(iqq[i][j], iqqs[i][j]);
    end
    iqq = {{qq, qq}, xq};
    iqqs = {qq, qq, xq};
    `checkd(iqq.size(), 5);
    foreach (iqqs[i]) `checkd(iqq[i].size(), iqqs[i].size());
    // Each standard equivalent, also with a context-determined operand, extended as it is
    // self-determined, as warned
    c8 = 8'h01;
    q = '{7, 8};
    // verilator lint_off WIDTHEXPAND
    r = {{q, ~c8}, 2};
    rs = {q, ~c8, 2};
    // verilator lint_on WIDTHEXPAND
    `checkd(r.size(), 4);
    foreach (rs[i]) `checkd(r[i], rs[i]);
    `checkd(r[2], 'hfe);
    a2 = '{11, 12};
    iqq = {{a2, 13}, xq};
    tv = {a2, 13};
    iqqs = {tv, xq};
    `checkd(iqq.size(), 2);
    foreach (iqqs[i]) begin
      `checkd(iqq[i].size(), iqqs[i].size());
      foreach (iqqs[i][j]) `checkd(iqq[i][j], iqqs[i][j]);
    end
    // verilator lint_off WIDTHEXPAND
    iqq = {{~c8, 13}, xq};
    tv = {~c8, 13};
    // verilator lint_on WIDTHEXPAND
    iqqs = {tv, xq};
    foreach (iqqs[i]) foreach (iqqs[i][j]) `checkd(iqq[i][j], iqqs[i][j]);
    `checkd(iqq[0][0], 'hfe);
    // Braces as a conditional operand beside an unpacked array, and their standard equivalent
    for (int k = 0; k < 2; ++k) begin
      sel = k[0];
      r = {sel ? qt'{8, 9} : {32'd1, 32'd2}, 5};
      `checkd(r.size(), 3);
      `checkd(r[0], sel ? 8 : 1);
      `checkd(r[1], sel ? 9 : 2);
      `checkd(r[2], 5);
      // verilator lint_off WIDTHEXPAND
      r = {sel ? qt'{8, 9} : {~c8, 8'd2}, 5};
      tq = {~c8, 8'd2};
      // verilator lint_on WIDTHEXPAND
      rs = {sel ? qt'{8, 9} : tq, 5};
      `checkd(r.size(), rs.size());
      foreach (rs[i]) `checkd(r[i], rs[i]);
      `checkd(r[0], sel ? 8 : 'hfe);
      // verilator lint_off WIDTHEXPAND
      r = {sel ? '{8, 9} : {~c8, 8'd2}, 5};
      // verilator lint_on WIDTHEXPAND
      foreach (rs[i]) `checkd(r[i], rs[i]);
      r = {sel ? '{8, 9} : {32'd1, 32'd2}, 5};
      `checkd(r[0], sel ? 8 : 1);
      r = {sel ? {32'd1, 32'd2} : qt'{8, 9}, 5};
      `checkd(r.size(), 3);
      `checkd(r[0], sel ? 1 : 8);
      `checkd(r[1], sel ? 2 : 9);
      // The only item, for elements that are queues
      iqq = {sel ? a2 : {32'd21, 32'd22}};
      `checkd(iqq.size(), 1);
      `checkd(iqq[0].size(), 2);
      `checkd(iqq[0][0], sel ? 11 : 21);
      `checkd(iqq[0][1], sel ? 12 : 22);
    end
    // Braces beside an unpacked array in a nested conditional take its type, as the conditionals
    // do, as their standard equivalent does
    for (int k = 0; k < 4; ++k) begin
      bit s2;
      s2 = k[0];
      sel = k[1];
      tq = {32'd1, 32'd2};
      tv = {32'd3, 32'd4};
      r = {s2 ? (sel ? q : {32'd1, 32'd2}) : q, 5};
      rs = {s2 ? (sel ? q : tq) : q, 5};
      `checkd(r.size(), 3);
      `checkd(rs.size(), 3);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      `checkd(r[0], (s2 && !sel) ? 1 : 7);
      r = {s2 ? q : (sel ? {32'd1, 32'd2} : {32'd3, 32'd4}), 5};
      rs = {s2 ? q : (sel ? tq : tv), 5};
      `checkd(r.size(), 3);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      `checkd(r[0], s2 ? 7 : (sel ? 1 : 3));
      r = {s2 ? (sel ? {32'd1, 32'd2} : q) : (sel ? q : {32'd3, 32'd4}), 5};
      rs = {s2 ? (sel ? tq : q) : (sel ? q : tv), 5};
      `checkd(r.size(), 3);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      `checkd(r[0], s2 ? (sel ? 1 : 7) : (sel ? 7 : 3));
      r = {s2 ? (sel ? qt'{8, 9} : {32'd1, 32'd2}) : qt'{3, 4}, 5};
      rs = {s2 ? (sel ? qt'{8, 9} : tq) : qt'{3, 4}, 5};
      `checkd(r.size(), 3);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      `checkd(r[0], s2 ? (sel ? 8 : 1) : 3);
      r = {s2 ? (sel ? '{8, 9} : {32'd1, 32'd2}) : qt'{3, 4}, 5};
      foreach (rs[i]) `checkd(r[i], rs[i]);
    end
    // Braces beside an unpacked array, as the only item and beside others, take its type
    for (int k = 0; k < 2; ++k) begin
      typedef string sqt[$];
      typedef byte bqt[$];
      sqt sq;
      sqt sr;
      sqt srs;
      sqt sv;
      bqt bq;
      bqt br;
      bqt brs;
      bqt bv;
      sel = k[0];
      tq = {32'd1, 32'd2};
      r = {sel ? q : {32'd1, 32'd2}};
      rs = {sel ? q : tq};
      `checkd(r.size(), 2);
      `checkd(rs.size(), 2);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      `checkd(r[0], sel ? 7 : 1);
      sq = '{"p", "q"};
      sv = {"a", "b"};
      sr = {sel ? sq : {"a", "b"}};
      srs = {sel ? sq : sv};
      `checkd(sr.size(), 2);
      `checkd(srs.size(), 2);
      foreach (srs[i]) `checks(sr[i], srs[i]);
      `checks(sr[0], sel ? "p" : "a");
      bq = '{8'd7, 8'd8};
      bv = {8'd1, 8'd2};
      br = {sel ? bq : {8'd1, 8'd2}, 8'd5};
      brs = {sel ? bq : bv, 8'd5};
      `checkd(br.size(), 3);
      `checkd(brs.size(), 3);
      foreach (brs[i]) `checkd(br[i], brs[i]);
      `checkd(br[0], sel ? 7 : 1);
      // An explicit replication once is taken as before, with no warning
      r = {sel ? q : {1{32'd1, 32'd2}}, 5};
      `checkd(r.size(), 3);
      `checkd(r[0], sel ? 7 : 1);
      `checkd(r[1], sel ? 8 : 2);
    end
    // Braces of an array of elements equivalent to the elements, of another range
    begin
      int m01[2][0:1];
      p2 qe[$];
      p2 qes[$];
      m01[0] = '{1, 2};
      m01[1] = '{3, 4};
      qe = {{m01}, p2'{5, 6}};
      qes = {m01, p2'{5, 6}};
      `checkd(qe.size(), 3);
      `checkd(qes.size(), 3);
      foreach (qes[i]) foreach (qes[i][j]) `checkd(qe[i][j], qes[i][j]);
      `checkd(qe[0][1], 1);
      `checkd(qe[0][0], 2);
      qe = {{m01}, {m01}};
      qes = {m01, m01};
      `checkd(qe.size(), 4);
      foreach (qes[i]) foreach (qes[i][j]) `checkd(qe[i][j], qes[i][j]);
    end
    // Braces of an array forming an element that is a fixed-size array, beside others
    begin
      p2 qe[$];
      p2 qes[$];
      p2 xv;
      fa = '{1, 2};
      qe = {{fa}, p2'{5, 6}};
      xv = {fa};
      qes = {xv, p2'{5, 6}};
      `checkd(qe.size(), 2);
      foreach (qes[i]) foreach (qes[i][j]) `checkd(qe[i][j], qes[i][j]);
      `checkd(qe[0][1], 1);
      `checkd(qe[0][0], 2);
    end
    // Braces nested in braces of arrays of the elements are spliced too
    begin
      iq_t rq[$];
      iq_t rqs[$];
      qq = '{iq_t'{1, 2}, iq_t'{3}};
      xq = '{6};
      rq = {{qq, {qq}}, xq};
      rqs = {qq, qq, xq};
      `checkd(rq.size(), 5);
      foreach (rqs[i]) begin
        `checkd(rq[i].size(), rqs[i].size());
        foreach (rqs[i][j]) `checkd(rq[i][j], rqs[i][j]);
      end
    end
    // Braces nested in braces of an array, holding no array, are an element
    begin
      q = '{7, 8};
      r = {{q, {16'd1, 16'd2}}, 3};
      rs = {q, {16'd1, 16'd2}, 3};
      `checkd(r.size(), 4);
      `checkd(rs.size(), 4);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      `checkd(r[2], 'h10002);
    end
    // Braces and patterns as conditional operands, and their standard equivalent, a function
    for (int k = 0; k < 2; ++k) begin
      sel = k[0];
      q = '{7, 8};
      r = {sel ? q : {32'd1, 32'd2}, 5};
      rs = {sel ? q : pair12(), 5};
      `checkd(r.size(), 3);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      r = {sel ? '{8, 9} : {32'd1, 32'd2}, 5};
      rs = {sel ? pattern89() : pair12(), 5};
      `checkd(r.size(), 3);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      calls = 0;
      rs = {sel ? q : pair12Counted(), 5};
      `checkd(calls, sel ? 0 : 1);
      `checkd(rs[0], sel ? 7 : 1);
    end
    // Braces taken as the assignment pattern of an element, holding one of its elements
    begin
      typedef int row_t[3:2];
      typedef row_t tile_t[8:8];
      row_t row;
      tile_t tiles[$];
      tile_t tilesStd[$];
      tile_t tile;
      row = '{1, 2};
      tiles = {{row}};
      tile = {row};
      tilesStd = {tile};
      `checkd(tiles.size(), 1);
      `checkd(tiles[0][8][3], 1);
      `checkd(tiles[0][8][2], 2);
      `checkd(tilesStd[0][8][3], tiles[0][8][3]);
      `checkd(tilesStd[0][8][2], tiles[0][8][2]);
    end
    // Braces holding an array of a derived class, as an item for elements of its base class
    begin
      ClsD dh;
      ClsD dhq[$];
      ClsB e;
      ClsB br[$];
      ClsB brs[$];
      dh = new;
      dh.x = 3;
      dhq.push_back(dh);
      e = new;
      e.x = 4;
      br = {{dhq}, e};
      brs = {dhq, e};
      `checkd(br.size(), 2);
      foreach (brs[i]) if (br[i] != brs[i]) `stop;
      `checkd(br[0].x, 3);
      `checkd(br[1].x, 4);
    end
    // Braces beside an unpacked array in a conditional three deep take its type
    for (int k = 0; k < 8; ++k) begin
      bit s1;
      bit s2;
      bit s3;
      {s3, s2, s1} = k[2:0];
      q = '{7, 8};
      r = {s3 ? (s2 ? (s1 ? q : {32'd1, 32'd2}) : {32'd3, 32'd4}) : {32'd5, 32'd6}, 9};
      `checkd(r.size(), 3);
      `checkd(r[0], s3 ? (s2 ? (s1 ? 7 : 1) : 3) : 5);
      `checkd(r[2], 9);
      // Beside a scalar, braces are a vector concatenation, an element
      r = {q, s1 ? (s2 ? (s3 ? 32'd5 : {32'd2}) : {32'd1}) : {32'd0}, 9};
      `checkd(r.size(), 4);
      `checkd(r[2], s1 ? (s2 ? (s3 ? 5 : 2) : 1) : 0);
      r = {q, s1 ? 32'd5 : (s2 ? {32'd1} : {32'd2}), 9};
      `checkd(r.size(), 4);
      `checkd(r[2], s1 ? 5 : (s2 ? 1 : 2));
    end
    // Braces holding a dynamic array, or arrays of the same arrays of class handles
    begin
      typedef ClsD dq_t[$];
      int dd[];
      ClsD dh;
      dq_t dqq[$];
      dq_t dqq2[$];
      dq_t dqqs[$];
      ClsB bq[$];
      ClsB bq2[$];
      ClsB b;
      dd = new[2];
      dd[0] = 3;
      dd[1] = 4;
      r = {{dd}, 2};
      rs = {dd, 2};
      `checkd(r.size(), 3);
      foreach (rs[i]) `checkd(r[i], rs[i]);
      dh = new;
      dqq = '{'{dh}};
      dqq2 = {{dqq}, dq_t'{dh, dh}};
      dqqs = {dqq, dq_t'{dh, dh}};
      `checkd(dqq2.size(), 2);
      `checkd(dqq2[1].size(), dqqs[1].size());
      // Braces beside an array of the same class
      b = new;
      bq2 = '{b};
      for (int k = 0; k < 2; ++k) begin
        sel = k[0];
        bq = {sel ? bq2 : {b, b}, b};
        `checkd(bq.size(), sel ? 2 : 3);
      end
    end
    // Braces holding an array of rows of the same class in other bounds, equivalent to the
    // elements (IEEE 1800-2023 6.22.2)
    begin
      typedef ClsB brow_t[9:8];
      brow_t bqr[$];
      brow_t bqrs[$];
      ClsB bm[2][3:2];
      brow_t btail;
      bm[0][3] = new;
      bm[0][3].x = 1;
      bm[1][2] = new;
      bm[1][2].x = 4;
      btail[9] = new;
      btail[9].x = 5;
      bqr = {{bm}, btail};
      bqrs = {bm, btail};
      `checkd(bqr.size(), 3);
      foreach (bqrs[i]) foreach (bqrs[i][j]) if (bqr[i][j] != bqrs[i][j]) `stop;
      `checkd(bqr[0][9].x, 1);
      `checkd(bqr[1][8].x, 4);
      `checkd(bqr[2][9].x, 5);
    end
    // Braces forming an element that is a queue, holding an array of elements of another type
    begin
      byte fb[2];
      iq_t e;
      iq_t eq[$];
      iq_t eqs[$];
      fb = '{8'd1, 8'd2};
      // verilator lint_off WIDTHEXPAND
      eq = {{fb}};
      e = {fb};
      // verilator lint_on WIDTHEXPAND
      eqs = {e};
      `checkd(eq.size(), 1);
      `checkd(eq[0].size(), eqs[0].size());
      foreach (eqs[0][i]) `checkd(eq[0][i], eqs[0][i]);
      `checkd(eq[0][1], 2);
    end
    // Braces forming an element of a fixed-size target
    begin
      iq_t fq2[2];
      iq_t fq2s[2];
      int f2[2];
      fq2 = {{4, 5, 6}, {7}};
      fq2s = '{{4, 5, 6}, {7}};
      foreach (fq2s[i]) begin
        `checkd(fq2[i].size(), fq2s[i].size());
        foreach (fq2s[i][j]) `checkd(fq2[i][j], fq2s[i][j]);
      end
      `checkd(fq2[0].size(), 3);
      `checkd(fq2[0][2], 6);
      `checkd(fq2[1][0], 7);
      // Beside a queue of the elements, the number of elements known at run time
      qq = '{iq_t'{1}};
      fq2 = {{4, 5}, qq};
      fq2s = {iq_t'{4, 5}, qq};
      foreach (fq2s[i]) begin
        `checkd(fq2[i].size(), fq2s[i].size());
        foreach (fq2s[i][j]) `checkd(fq2[i][j], fq2s[i][j]);
      end
      `checkd(fq2[1][0], 1);
      q = '{7, 8};
      f2 = {{q[0]}, 2};
      `checkd(f2[0], 7);
      `checkd(f2[1], 2);
    end
    // Braces taken as the assignment pattern of an element of a fixed-size target, holding one
    // of its elements
    begin
      typedef int row_t[3:2];
      typedef row_t tile_t[8:8];
      row_t row;
      tile_t tile;
      tile_t tiles[1];
      tile_t tilesStd[1];
      row = '{1, 2};
      tiles = {{row}};
      tile = {row};
      tilesStd = {tile};
      `checkd(tiles[0][8][3], 1);
      `checkd(tiles[0][8][2], 2);
      `checkd(tilesStd[0][8][3], tiles[0][8][3]);
    end
    // A pattern without a type as a conditional operand, for a fixed-size target, takes the
    // element type
    begin
      typedef int r2_t[3:2];
      r2_t rx;
      r2_t ry;
      r2_t rd[2];
      r2_t rds[2];
      rx = '{1, 2};
      ry = '{3, 4};
      for (int k = 0; k < 2; ++k) begin
        sel = k[0];
        rd = {sel ? '{9, 8} : rx, ry};
        rds = {sel ? r2_t'{9, 8} : rx, ry};
        foreach (rds[i]) foreach (rds[i][j]) `checkd(rd[i][j], rds[i][j]);
        `checkd(rd[0][3], sel ? 9 : 1);
      end
    end
    // Braces in a conditional operand beside an element that is a queue, for a fixed-size target,
    // take its type, as items there are elements
    begin
      iq_t fqc[2];
      iq_t ef;
      int xv;
      q = '{1, 2};
      xv = 5;
      for (int k = 0; k < 2; ++k) begin
        sel = k[0];
        fqc = {sel ? q : {xv}, q};
        ef = {xv};
        `checkd(fqc[0].size(), sel ? 2 : 1);
        `checkd(fqc[0][0], sel ? 1 : 5);
        `checkd(fqc[1][1], 2);
        fqc = {sel ? {xv} : q, q};
        `checkd(fqc[0][0], sel ? 5 : 1);
        fqc = {(sel ? q : {xv}), q};
        `checkd(fqc[0][0], sel ? 1 : 5);
        fqc = {sel ? q : {5}, {6}};
        `checkd(fqc[0][0], sel ? 1 : 5);
        `checkd(fqc[1][0], 6);
        fqc = {sel ? q : {7}, q};
        `checkd(fqc[0][0], sel ? 1 : 7);
        fqc = {sel ? q : {7, 8}, q};
        `checkd(fqc[0].size(), 2);
        `checkd(fqc[0][0], sel ? 1 : 7);
        `checkd(fqc[0][1], sel ? 2 : 8);
        fqc = {sel ? q : ef, q};
        `checkd(fqc[0][0], sel ? 1 : 5);
      end
    end
    // The same in a declaration, a parameter and an assignment
    begin
      int pm23[2][3];
      pm23 = {{1, 2, 3}, {4, 5, 6}};
      foreach (m23s[i, j]) begin
        `checkd(m23[i][j], m23s[i][j]);
        `checkd(LM23[i][j], m23s[i][j]);
        `checkd(pm23[i][j], m23s[i][j]);
      end
      `checkd(pm23[1][2], 6);
    end
    // Braces holding an array of rows whose range descends, which keep their left-to-right
    // order, as the array does without braces (IEEE 1800-2023 10.10)
    begin
      typedef int irow_t[9:8];
      typedef ClsB crow_t[9:8];
      int im[3:2][3:2];
      ClsB cm[3:2][3:2];
      irow_t iqo[$];
      irow_t ido[];
      irow_t itail;
      crow_t cqo[$];
      crow_t cdo[];
      crow_t ctail;
      im[3] = '{1, 2};
      im[2] = '{3, 4};
      itail = '{5, 6};
      foreach (cm[i, j]) begin
        cm[i][j] = new;
        cm[i][j].x = im[i][j];
      end
      foreach (ctail[j]) begin
        ctail[j] = new;
        ctail[j].x = itail[j];
      end
      iqo = {{im}, itail};
      ido = {{im}, itail};
      cqo = {{cm}, ctail};
      cdo = {{cm}, ctail};
      for (int k = 0; k < 3; ++k) begin
        `checkd(iqo[k][9], 2 * k + 1);
        `checkd(iqo[k][8], 2 * k + 2);
        `checkd(ido[k][9], 2 * k + 1);
        `checkd(ido[k][8], 2 * k + 2);
        `checkd(cqo[k][9].x, 2 * k + 1);
        `checkd(cqo[k][8].x, 2 * k + 2);
        `checkd(cdo[k][9].x, 2 * k + 1);
        `checkd(cdo[k][8].x, 2 * k + 2);
      end
      iqo = {im, itail};
      cqo = {cm, ctail};
      `checkd(iqo[0][9], 1);
      `checkd(iqo[1][8], 4);
      `checkd(cqo[0][9].x, 1);
      `checkd(cqo[1][8].x, 4);
    end
    // Braces as both operands of a conditional item, for a fixed-size target of elements that
    // are queues, take the element type
    begin
      iq_t fqb[2];
      int xb;
      q = '{1, 2};
      xb = 5;
      for (int k = 0; k < 2; ++k) begin
        sel = k[0];
        fqb = {sel ? {xb} : {xb, xb}, q};
        `checkd(fqb[0].size(), sel ? 1 : 2);
        `checkd(fqb[0][0], 5);
        `checkd(fqb[1][1], 2);
        fqb = {sel ? {xb} : {7}, q};
        `checkd(fqb[0][0], sel ? 5 : 7);
        fqb = {sel ? {xb} : {xb, xb}, {xb}};
        `checkd(fqb[0].size(), sel ? 1 : 2);
        `checkd(fqb[1].size(), 1);
        `checkd(fqb[1][0], 5);
      end
    end
    // An element beside an array as operands of a conditional item is one element of that
    // array, as by its standard equivalent, an assignment pattern of the array's type
    begin
      localparam bit P = 1'b0;
      bit s2;
      int xe;
      logic [1:0] v;
      int rq[$];
      int qone[$];
      shortint sqe[$];
      int dye[];
      int rds[];
      int fe2[2];
      int bqe[$:1];
      int rbq[$:3];
      for (int k = 0; k < 2; ++k) begin
        sel = 1'($urandom_range(k, k));
        s2 = !sel;
        q = '{7, 8};
        qone = '{6};
        xe = 31;
        v = 2'b10;
        rq = {sel ? q : xe + 1};
        `checkd(rq.size(), sel ? 2 : 1);
        `checkd(rq[0], sel ? 7 : 32);
        rq = {sel ? xe + 1 : q, 9};
        `checkd(rq.size(), sel ? 2 : 3);
        `checkd(rq[0], sel ? 32 : 7);
        `checkd(rq[rq.size()-1], 9);
        // verilator lint_off WIDTHEXPAND
        rq = {sel ? q : $signed(v)};
        `checkd(rq[0], sel ? 7 : -2);
        rq = {sel ? q : v};
        `checkd(rq[0], sel ? 7 : 2);
        // Assigned to an element, so of its width
        rq = {sel ? q : v + 2'd2};
        `checkd(rq[0], sel ? 7 : 4);
        // verilator lint_on WIDTHEXPAND
        rq = {sel ? q : (s2 ? int'(xe) : qone)};
        `checkd(rq.size(), sel ? 2 : 1);
        `checkd(rq[0], sel ? 7 : 31);
        rq = {P ? q : xe};
        `checkd(rq.size(), 1);
        `checkd(rq[0], 31);
        sqe = '{-3};
        // The element is converted to the array's elements, which are narrower
        // verilator lint_off WIDTHTRUNC
        // verilator lint_off WIDTHEXPAND
        rq = {sel ? sqe : xe - 35};
        // verilator lint_on WIDTHEXPAND
        // verilator lint_on WIDTHTRUNC
        `checkd(rq.size(), 1);
        `checkd(rq[0], sel ? -3 : -4);
        dye = '{5};
        rds = {sel ? dye : xe + 1};
        `checkd(rds.size(), 1);
        `checkd(rds[0], sel ? 5 : 32);
        fe2 = {sel ? qone : xe + 1, 9};
        `checkd(fe2[0], sel ? 6 : 32);
        `checkd(fe2[1], 9);
        // Beside a bounded queue, or for a bounded queue target
        bqe = '{4};
        rq = {sel ? bqe : xe + 1};
        `checkd(rq.size(), 1);
        `checkd(rq[0], sel ? 4 : 32);
        rds = {sel ? bqe : xe + 1};
        `checkd(rds[0], sel ? 4 : 32);
        fe2 = {sel ? bqe : xe + 1, 9};
        `checkd(fe2[0], sel ? 4 : 32);
        rbq = {sel ? qone : xe + 1};
        `checkd(rbq.size(), 1);
        `checkd(rbq[0], sel ? 6 : 32);
        rbq = {sel ? dye : xe + 1};
        `checkd(rbq.size(), 1);
        `checkd(rbq[0], sel ? 5 : 32);
        rbq = {sel ? dye : '{default: 1'b1}};
        `checkd(rbq[0], sel ? 5 : -1);
        // Beside an array of another kind than the target
        rq = {sel ? dye : xe + 1};
        `checkd(rq.size(), 1);
        `checkd(rq[0], sel ? 5 : 32);
        rds = {sel ? qone : xe + 1};
        `checkd(rds[0], sel ? 6 : 32);
        fe2 = {sel ? dye : xe + 1, 9};
        `checkd(fe2[0], sel ? 5 : 32);
      end
      // Also with a condition known at compile time
      begin
        bit cs;
        logic [1:0] cv;
        int cq[$];
        int cd[];
        int cf[2];
        cs = 1'b0;
        cv = 2'b10;
        // verilator lint_off WIDTHEXPAND
        cq = {cs ? iq_t'{1} : $signed(cv)};
        `checkd(cq.size(), 1);
        `checkd(cq[0], -2);
        cq = {cs ? iq_t'{1} : cv + 2'd2};
        `checkd(cq[0], 4);
        // Beside an array of another kind than the target
        cd = '{6};
        cq = {cs ? cd : cv + 2'd2};
        `checkd(cq[0], 4);
        cf = {cs ? cd : cv + 2'd2, 9};
        `checkd(cf[0], 4);
        for (int k = 0; k < 2; ++k) begin
          cs = 1'b0;
          cq = {cs ? cd : cv + 2'd2};
          `checkd(cq[0], 4);
          cq = {cs ? cd : '{default: 1'b1}};
          `checkd(cq[0], -1);
          cf = {cs ? cd : cv + 2'd2, 9};
          `checkd(cf[0], 4);
        end
        // verilator lint_on WIDTHEXPAND
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
