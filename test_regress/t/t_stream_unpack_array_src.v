// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checka(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%p exp=%p\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A stream of one fixed-size unpacked array assigned to a stream: the elements are packed left to
// right (IEEE 1800-2023 11.4.14.1), and the target takes the bits it needs from the left of them
// (IEEE 1800-2023 11.4.14.3). Elements written hold 9 before, and other values after.

class Cls;
  byte unsigned a[0:6];
endclass

typedef struct {
  byte unsigned x;
  byte unsigned y;
  byte unsigned z;
} s3_t;

typedef struct {
  byte unsigned x;
  byte unsigned y;
} s2_t;

typedef struct packed {
  byte unsigned x;
  byte unsigned y;
} p2_t;

typedef enum logic [7:0] {
  E1 = 1,
  E3 = 3,
  E8 = 8
} e_t;

module t;
  bit dly_done;
  bit nba_done;
  bit once_done;
  int calls;

  // Test: into a slice, a whole array, from a slice, at a position held in a variable, and
  // with a descending part-select of an ascending array
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned out[0:2];
    byte unsigned row[0:2];
    byte unsigned b[0:5];
    int i;
    row = '{3, 1, 8};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{row}};
    e = '{9, 3, 1, 8, 9, 9, 9};
    `checka(a, e);
    out = '{9, 9, 9};
    {>>{out}} = {>>{row}};
    `checka(out, row);
    b = '{5, 6, 3, 1, 8, 7};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{b[2+:3]}};
    `checka(a, e);
    i = 1;
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[i+:3]}} = {>>{row}};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[3-:3]}} = {>>{row}};
    `checka(a, e);
  end

  // Test: into a descending array, at a constant position, and at a position read from the
  // array, which is read once, before its element is written, so is never out of bounds
  initial begin
    byte unsigned d[6:0];
    byte unsigned e[6:0];
    byte unsigned row[0:2];
    byte unsigned r2[0:1];
    row = '{3, 1, 8};
    d = '{9, 9, 9, 9, 9, 9, 9};
    {>>{d[4-:3]}} = {>>{row}};
    e = '{9, 9, 3, 1, 8, 9, 9};
    `checka(d, e);
    r2 = '{7, 9};
    d = '{6, 5, 4, 3, 2, 1, 7};
    {>>{d[d[3]-:2]}} = {>>{r2}};
    e = '{6, 5, 4, 7, 9, 1, 7};
    `checka(d, e);
    d = '{6, 5, 4, 3, 2, 1, 7};
    {>>{d[d[2]+:2]}} = {>>{r2}};
    `checka(d, e);
    d = '{6, 5, 4, 3, 2, 1, 7};
    {<<8{d[d[3]-:2]}} = {>>{r2}};
    e = '{6, 5, 4, 9, 7, 1, 7};
    `checka(d, e);
  end

  // Test: a position read from the array, read once before any element is written; an element
  // written with the value it holds; and the position held in another variable
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned row[0:2];
    byte unsigned k[0:2];
    byte unsigned ek[0:2];
    byte unsigned r2[0:1];
    int p;
    row = '{5, 6, 2};
    a = '{4, 1, 7, 9, 3, 8, 6};
    {>>{a[a[1]+:3]}} = {>>{row}};
    e = '{4, 5, 6, 2, 3, 8, 6};
    `checka(a, e);
    k = '{4, 1, 9};
    r2[0] = 6;
    r2[1] = k[2];
    {>>{k[k[1]+:2]}} = {>>{r2}};
    ek = '{4, 6, 9};
    `checka(k, ek);
    a = '{4, 1, 7, 9, 3, 8, 6};
    p = int'(a[1]);
    {>>{a[p+:3]}} = {>>{row}};
    `checka(a, e);
  end

  // Test: blocks reordered, of the source, of the target, or of both (IEEE 1800-2023 11.4.14.2)
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned row[0:2];
    row = '{3, 1, 8};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {<<8{row}};
    e = '{9, 8, 1, 3, 9, 9, 9};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    {<<8{a[1+:3]}} = {>>{row}};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    {<<byte{a[1+:3]}} = {>>{row}};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {<<{row}};
    e = '{9, 8'h10, 8'h80, 8'hc0, 9, 9, 9};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    {<<{a[1+:3]}} = {>>{row}};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    {<<8{a[1+:3]}} = {<<8{row}};
    e = '{9, 3, 1, 8, 9, 9, 9};
    `checka(a, e);
  end

  // Test: elements of other types and widths, whose bits the stream carries
  initial begin
    int ia[0:6];
    int ie[0:6];
    int irow[0:2];
    logic [7:0] la[0:3];
    logic [7:0] le[0:3];
    logic [7:0] lrow[0:1];
    bit [3:0] n6[0:5];
    bit [3:0] ne[0:5];
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned row[0:2];
    byte unsigned row4[0:3];
    shortint unsigned sh[0:0];
    p2_t pa[0:1];
    e_t ea[0:2];
    byte unsigned m2[0:1][0:1];
    byte unsigned me[0:1][0:1];
    irow = '{32'h11223344, 5, -7};
    ia = '{9, 9, 9, 9, 9, 9, 9};
    {>>{ia[1+:3]}} = {>>{irow}};
    ie = '{9, 32'h11223344, 5, -7, 9, 9, 9};
    `checka(ia, ie);
    lrow = '{8'h31, 8'h42};
    la = '{9, 9, 9, 9};
    {>>{la[1+:2]}} = {>>{lrow}};
    le = '{9, 8'h31, 8'h42, 9};
    `checka(la, le);
    row = '{8'h31, 8'h42, 8'h53};
    n6 = '{15, 15, 15, 15, 15, 15};
    {>>{n6}} = {>>{row}};
    ne = '{3, 1, 4, 2, 5, 3};
    `checka(n6, ne);
    sh[0] = 16'h0306;
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:2]}} = {>>{sh}};
    e = '{9, 3, 6, 9, 9, 9, 9};
    `checka(a, e);
    // A wider source gives its leftmost bits
    row = '{3, 1, 8};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:2]}} = {>>{row}};
    e = '{9, 3, 1, 9, 9, 9, 9};
    `checka(a, e);
    pa[0] = '{3, 1};
    pa[1] = '{8, 7};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:4]}} = {>>{pa}};
    e = '{9, 3, 1, 8, 7, 9, 9};
    `checka(a, e);
    m2 = '{'{3, 1}, '{8, 7}};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:4]}} = {>>{m2}};
    `checka(a, e);
    row4 = '{3, 1, 8, 7};
    m2 = '{'{9, 9}, '{9, 9}};
    {>>{m2}} = {>>{row4}};
    me = '{'{3, 1}, '{8, 7}};
    `checka(m2, me);
    ea = '{E3, E1, E8};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{ea}};
    e = '{9, 3, 1, 8, 9, 9, 9};
    `checka(a, e);
  end

  // Test: with an intra-assignment delay, the source is read before the delay, and the position
  // after it, its element written meanwhile
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned r2[0:1];
    byte unsigned row[0:2];
    a = '{4, 1, 7, 9, 3, 8, 6};
    r2 = '{5, 6};
    fork
      {>>{a[a[1]+:2]}} = #2{>>{r2}};
      #1 begin
        a[1] = 3;
        r2 = '{2, 2};
      end
    join
    e = '{4, 3, 7, 5, 6, 8, 6};
    `checka(a, e);
    row = '{3, 1, 8};
    a = '{9, 9, 9, 9, 9, 9, 9};
    fork
      {>>{a[1+:3]}} = #2{>>{row}};
      #1 row = '{2, 2, 2};
    join
    e = '{9, 3, 1, 8, 9, 9, 9};
    `checka(a, e);
    dly_done = 1;
  end

  // Test: a nonblocking assignment, whose position is read when it is executed
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned r2[0:1];
    a = '{4, 1, 7, 9, 3, 8, 6};
    r2 = '{5, 6};
    {>>{a[a[1]+:2]}} <= {>>{r2}};
    a[1] = 3;
    #1;
    e = '{4, 5, 6, 9, 3, 8, 6};
    `checka(a, e);
    nba_done = 1;
  end

  // Test: the source reads the array written, and is read whole before any element is written
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    a = '{3, 1, 8, 9, 4, 5, 6};
    {>>{a[1+:3]}} = {>>{a[0+:3]}};
    e = '{3, 3, 1, 8, 4, 5, 6};
    `checka(a, e);
    a = '{4, 1, 7, 9, 3, 8, 6};
    {>>{a[a[1]+:2]}} = {>>{a[4+:2]}};
    e = '{4, 3, 8, 9, 3, 8, 6};
    `checka(a, e);
  end

  // Test: the source is read once, before any element is written, streamed into the slice or
  // not: also when its position calls a function, when its position or size is read from the
  // array written, when it is the slice written, reordered, and with a nonblocking assignment or
  // an intra-assignment delay, after which the source is not read again
  function automatic int pos2();
    ++calls;
    return 2;
  endfunction
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned b[0:5];
    byte unsigned q[$];
    int i;
    b = '{5, 6, 3, 1, 8, 7};
    e = '{9, 3, 1, 8, 9, 9, 9};
    calls = 0;
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{b[pos2()+:3]}};
    `checka(a, e);
    `checkd(calls, 1);
    calls = 0;
    a = '{9, 9, 9, 9, 9, 9, 9};
    a[1+:3] = {>>{b[pos2()+:3]}};
    `checka(a, e);
    `checkd(calls, 1);
    a = '{9, 2, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{b[a[1]+:3]}};
    `checka(a, e);
    a = '{9, 2, 9, 9, 9, 9, 9};
    a[1+:3] = {>>{b[a[1]+:3]}};
    `checka(a, e);
    q = '{3, 1, 8, 7};
    a = '{9, 2, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{q[0:a[1]]}};
    `checka(a, e);
    a = '{9, 2, 9, 9, 9, 9, 9};
    a[1+:3] = {>>{q[0:a[1]]}};
    `checka(a, e);
    a = '{2, 1, 3, 1, 8, 4, 6};
    {>>{a[0+:3]}} = {>>{a[a[0]+:3]}};
    e = '{3, 1, 8, 1, 8, 4, 6};
    `checka(a, e);
    a = '{2, 1, 3, 1, 8, 4, 6};
    a[0+:3] = {>>{a[a[0]+:3]}};
    `checka(a, e);
    a = '{9, 3, 1, 8, 9, 9, 9};
    {>>{a[1+:3]}} = {<<8{a[1+:3]}};
    e = '{9, 8, 1, 3, 9, 9, 9};
    `checka(a, e);
    a = '{9, 3, 1, 8, 9, 9, 9};
    a[1+:3] = {<<8{a[1+:3]}};
    `checka(a, e);
    e = '{9, 3, 1, 8, 9, 9, 9};
    i = 2;
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} <= {>>{b[i+:3]}};
    i = 0;
    b = '{7, 7, 7, 7, 7, 7};
    #1;
    `checka(a, e);
    b = '{5, 6, 3, 1, 8, 7};
    i = 2;
    a = '{9, 9, 9, 9, 9, 9, 9};
    a[1+:3] <= {>>{b[i+:3]}};
    i = 0;
    b = '{7, 7, 7, 7, 7, 7};
    #1;
    `checka(a, e);
    b = '{5, 6, 3, 1, 8, 7};
    i = 2;
    a = '{9, 9, 9, 9, 9, 9, 9};
    fork
      a[1+:3] = #2{>>{b[i+:3]}};
      #1 begin
        i = 0;
        b = '{7, 7, 7, 7, 7, 7};
      end
    join
    `checka(a, e);
    a = '{2, 1, 3, 1, 8, 4, 6};
    fork
      {>>{a[0+:3]}} = #2{>>{a[a[0]+:3]}};
      #1 a[0] = 4;
    join
    e = '{3, 1, 8, 1, 8, 4, 6};
    `checka(a, e);
    once_done = 1;
  end

  // Test: an element of an outer dimension selected by an element of the array, a slice of an
  // element, a member of a class object, and an automatic variable
  function automatic void fill_auto(int s, output byte unsigned fo[0:6]);
    byte unsigned fr[0:2];
    fo = '{9, 9, 9, 9, 9, 9, 9};
    fr = '{3, 1, 8};
    {>>{fo[s+:3]}} = {>>{fr}};
  endfunction
  initial begin
    int m[0:2][0:2];
    int me[0:2][0:2];
    int irow[0:2];
    byte unsigned b2[0:2][0:2];
    byte unsigned be[0:2][0:2];
    byte unsigned r2[0:1];
    byte unsigned row[0:2];
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    Cls c;
    m = '{'{1, 4, 4}, '{5, 5, 5}, '{6, 6, 6}};
    irow = '{3, 1, 8};
    {>>{m[m[0][0]]}} = {>>{irow}};
    me = '{'{1, 4, 4}, '{3, 1, 8}, '{6, 6, 6}};
    `checka(m, me);
    b2 = '{'{9, 9, 9}, '{9, 9, 9}, '{9, 9, 9}};
    r2 = '{1, 8};
    {>>{b2[1][0+:2]}} = {>>{r2}};
    be = '{'{9, 9, 9}, '{1, 8, 9}, '{9, 9, 9}};
    `checka(b2, be);
    c = new;
    c.a = '{9, 9, 9, 9, 9, 9, 9};
    row = '{3, 1, 8};
    {>>{c.a[1+:3]}} = {>>{row}};
    e = '{9, 3, 1, 8, 9, 9, 9};
    `checka(c.a, e);
    fill_auto(1, a);
    `checka(a, e);
  end

  // Test: other stream targets: a packed value, a queue, an unpacked structure, and several items
  initial begin
    byte unsigned row[0:2];
    byte unsigned row4[0:3];
    bit [23:0] w;
    byte unsigned q[$];
    byte unsigned eq[$];
    s3_t st;
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned t2[0:1];
    byte unsigned e2[0:1];
    byte unsigned x8;
    row = '{3, 1, 8};
    w = 24'h090909;
    {>>{w}} = {>>{row}};
    `checkd(w, 24'h030108);
    q = '{9};
    {>>{q}} = {>>{row}};
    eq = '{3, 1, 8};
    `checka(q, eq);
    st.x = 9;
    st.y = 9;
    st.z = 9;
    {>>{st}} = {>>{row}};
    `checkd(st.x, 3);
    `checkd(st.y, 1);
    `checkd(st.z, 8);
    row4 = '{3, 1, 8, 7};
    a = '{9, 9, 9, 9, 9, 9, 9};
    x8 = 9;
    {>>{a[1+:3], x8}} = {>>{row4}};
    e = '{9, 3, 1, 8, 9, 9, 9};
    `checka(a, e);
    `checkd(x8, 7);
    t2 = '{9, 9};
    x8 = 9;
    {>>{x8, t2}} = {>>{row}};
    e2 = '{1, 8};
    `checka(t2, e2);
    `checkd(x8, 3);
  end

  // Test: streams lowered otherwise: of several operands, of a stream, of a queue, of an array of
  // unpacked structures, and into a slice not streamed
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned row[0:2];
    byte unsigned r1[0:0];
    byte unsigned r2[0:1];
    byte unsigned q[$];
    byte unsigned b8;
    s2_t sa[0:1];
    row = '{3, 1, 8};
    e = '{9, 3, 1, 8, 9, 9, 9};
    r1 = '{3};
    r2 = '{1, 8};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{r1, r2}};
    `checka(a, e);
    b8 = 3;
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{b8, r2}};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{{>>{row}}}};
    `checka(a, e);
    q = '{3, 1, 8};
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:3]}} = {>>{q}};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    a[1+:3] = {>>{row}};
    `checka(a, e);
    sa[0].x = 3;
    sa[0].y = 1;
    sa[1].x = 8;
    sa[1].y = 7;
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:4]}} = {>>{sa}};
    e = '{9, 3, 1, 8, 7, 9, 9};
    `checka(a, e);
    a = '{9, 9, 9, 9, 9, 9, 9};
    {>>{a[1+:4]}} = {<<8{sa}};
    e = '{9, 7, 8, 1, 3, 9, 9};
    `checka(a, e);
  end

  // Test: elements of odd widths, of values set at run time, against their packed value; into
  // narrower elements, right to left, and from a source with more bits than the target needs
  initial begin
    bit [6:0] r7[0:4];
    bit [4:0] t5[0:8];
    bit [4:0] e5[0:8];
    bit [34:0] p35;
    bit [34:0] w35[0:1];
    bit [32:0] t33[0:3];
    bit [32:0] e33[0:3];
    bit [69:0] p70;
    foreach (r7[k]) r7[k] = 7'($urandom);
    p35 = {r7[0], r7[1], r7[2], r7[3], r7[4]};
    t5 = '{default: 5'd9};
    {>>{t5[1+:7]}} = {>>{r7}};
    e5 = '{default: 5'd9};
    for (int k = 0; k < 7; ++k) e5[1+k] = p35[34-5*k-:5];
    `checka(t5, e5);
    t5 = '{default: 5'd9};
    {<<5{t5[1+:7]}} = {>>{r7}};
    e5 = '{default: 5'd9};
    for (int k = 0; k < 7; ++k) e5[7-k] = p35[34-5*k-:5];
    `checka(t5, e5);
    foreach (w35[k]) w35[k] = {3'($urandom), $urandom};
    p70 = {w35[0], w35[1]};
    t33 = '{default: 33'd9};
    {>>{t33[1+:2]}} = {>>{w35}};
    e33 = '{default: 33'd9};
    e33[1] = p70[69-:33];
    e33[2] = p70[36-:33];
    `checka(t33, e33);
  end

  initial begin
    #10;
    `checkd(dly_done, 1);
    `checkd(nba_done, 1);
    `checkd(once_done, 1);
  end
endmodule
