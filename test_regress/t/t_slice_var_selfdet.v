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

// The position of a slice is self-determined (IEEE 1800-2023 11.5.1), whatever the array's bounds,
// and a slice not entirely within the array reads the default value and writes nothing
// (IEEE 1800-2023 7.4.5). Each element holds its index plus 1000.

class Cls;
  int a[0:6];
  int pos;
endclass

class Pos;
  static int sa[0:6];
  static task set_ref_field(ref int x[0:6]);
    x[sa[1]+:3] = '{3, 7, 8};
  endtask
  static task set_field_ref(ref int y[0:6]);
    sa[y[1]+:3] = '{3, 7, 8};
  endtask
  static task set_ref_ref(ref int x[0:6], ref int y[0:6]);
    x[y[1]+:3] = '{3, 7, 8};
  endtask
endclass

typedef struct {
  int arr[0:3];
  int n;
} s_t;

module t;
  int a0[0:511];
  int a5[5:516];
  int an[-300:300];
  int ad[516:5];

  initial begin
    foreach (a0[k]) a0[k] = k + 1000;
    foreach (a5[k]) a5[k] = k + 1000;
    foreach (an[k]) an[k] = k + 1000;
    foreach (ad[k]) ad[k] = k + 1000;
  end

  // Signed position: 8'hfc >> 1 is 126; 8'hfc >>> 1 is -2
  initial begin
    automatic byte r = -4;
    int s[2];
    #1;
    s = a5[r >> 1 +: 2];
    `checkd(s[0], 1126);
    `checkd(s[1], 1127);
    s = ad[r >> 1 +: 2];
    `checkd(s[0], 1127);
    `checkd(s[1], 1126);
    s = an[r >>> 1 +: 2];
    `checkd(s[0], 998);
    `checkd(s[1], 999);
    s = an[r >>> 1 -: 2];
    `checkd(s[0], 997);
    `checkd(s[1], 998);
    s = a5[r >>> 1 +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    s = an[r +: 2];
    `checkd(s[0], 996);
    `checkd(s[1], 997);
    s = a0[r +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    a5[r >> 1 +: 2] = '{7, 8};
    `checkd(a5[126], 7);
    `checkd(a5[127], 8);
  end

  // Signed arithmetic: 8'sd100 + 8'sd100 is -56
  initial begin
    automatic byte a = 100;
    automatic byte b = 100;
    int s[2];
    #2;
    s = an[a + b +: 2];
    `checkd(s[0], 944);
    `checkd(s[1], 945);
    s = a5[a + b +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    an[a + b +: 2] = '{9, 10};
    `checkd(an[-56], 9);
    `checkd(an[-55], 10);
    `checkd(an[200], 1200);
    `checkd(an[201], 1201);
  end

  // Unsigned position: 8'h80 << 1 is 0; adding the 32-bit 1 is 129
  initial begin
    automatic bit [7:0] u = 8'h80;
    int s[2];
    #3;
    s = a5[u << 1 +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    s = a0[u << 1 +: 2];
    `checkd(s[0], 1000);
    `checkd(s[1], 1001);
    s = a5[u >> 1 +: 2];
    `checkd(s[0], 1064);
    `checkd(s[1], 1065);
    s = a5[u + 1 +: 2];
    `checkd(s[0], 1129);
    `checkd(s[1], 1130);
    a5[u << 1 +: 2] = '{5, 6};
    `checkd(a5[256], 1256);
    `checkd(a5[257], 1257);
  end

  // Wide position
  initial begin
    automatic longint lw = -3;
    automatic bit [39:0] w = 40'h10_0000_0080;
    int s[2];
    #4;
    s = an[lw +: 2];
    `checkd(s[0], 997);
    `checkd(s[1], 998);
    s = an[lw >>> 1 +: 2];
    `checkd(s[0], 998);
    `checkd(s[1], 999);
    s = an[lw >> 1 +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    s = a5[w >> 30 +: 2];
    `checkd(s[0], 1064);
    `checkd(s[1], 1065);
    s = a5[w +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // The position or index selecting the target of an assignment is read once, before any
  // element is written, also when it reads the target itself (IEEE 1800-2023 4.9.3, 10.4.1)
  // Test: a queue, then a fixed-size array, written to a slice whose position is in the slice, also
  // through a comparison of part of the array
  initial begin
    int a[0:6];
    int e[0:6];
    int q[$];
    int f[0:2];
    int b2[0:1];
    a = '{0, 1, 2, 3, 4, 5, 6};
    q = '{3, 7, 8};
    a[a[1]+:3] = q;
    e = '{0, 3, 7, 8, 4, 5, 6};
    `checka(a, e);
    a = '{0, 1, 2, 3, 4, 5, 6};
    f = '{3, 7, 8};
    a[a[1]+:3] = f;
    `checka(a, e);
    a = '{0, 1, 2, 3, 4, 5, 6};
    b2 = '{0, 1};
    a[(a[0:1]==b2)?a[1] : 0+:3] = f;
    `checka(a, e);
  end

  // Test: descending targets, the first element written holding the position
  initial begin
    int d[6:0];
    int e[6:0];
    int q[$];
    int f[0:2];
    d = '{6, 5, 4, 3, 2, 1, 0};
    q = '{5, 2, 8};
    d[d[3]-:3] = q;
    e = '{6, 5, 4, 5, 2, 8, 0};
    `checka(d, e);
    d = '{6, 5, 4, 1, 2, 1, 0};
    f = '{2, 1, 8};
    d[d[3]+:3] = f;
    e = '{6, 5, 4, 2, 1, 8, 0};
    `checka(d, e);
  end

  // Test: the position through a 'ref' argument that is the target, and through a class member
  task automatic set_through(ref int x[0:6], ref int y[0:6], input int q[$]);
    x[y[1]+:3] = q;
  endtask
  initial begin
    int a[0:6];
    int e[0:6];
    int q[$];
    Cls c;
    a = '{0, 1, 2, 3, 4, 5, 6};
    q = '{3, 7, 8};
    set_through(a, a, q);
    e = '{0, 3, 7, 8, 4, 5, 6};
    `checka(a, e);
    c = new;
    c.a = '{0, 1, 2, 3, 4, 5, 6};
    c.a[c.a[1]+:3] = q;
    `checka(c.a, e);
    // A position in another member
    c.a = '{0, 1, 2, 3, 4, 5, 6};
    c.pos = 1;
    c.a[c.pos+:3] = q;
    `checka(c.a, e);
  end

  // Test: an element of an outer dimension whose index is in that element
  initial begin
    int m[0:3][0:2];
    int e[0:3][0:2];
    int r[0:2];
    m = '{'{0, 9, 9}, '{1, 1, 1}, '{2, 2, 2}, '{3, 3, 3}};
    r = '{2, 5, 6};
    m[m[0][0]] = r;
    e = '{'{2, 5, 6}, '{1, 1, 1}, '{2, 2, 2}, '{3, 3, 3}};
    `checka(m, e);
  end

  // Test: with an intra-assignment delay the position is read when the assignment resumes, once
  bit dly_done = 0;
  initial begin
    int a[0:6];
    int e[0:6];
    int q[$];
    a = '{0, 1, 2, 3, 4, 5, 6};
    q = '{5, 1, 9};
    fork
      a[a[1]+:3] = #2 q;
      #1 a[1] = 0;
    join
    e = '{5, 1, 9, 3, 4, 5, 6};
    `checka(a, e);
    dly_done = 1;
  end

  // Test: a nonblocking assignment reads the position when it is executed
  bit clk = 0;
  int na[0:6] = '{0, 1, 2, 3, 4, 5, 6};
  int nq[$] = '{3, 7, 8};
  always @(posedge clk) na[na[1]+:3] <= nq;
  bit nba_done = 0;
  initial begin
    int e[0:6];
    #1 clk = 1;
    @(na[1]);
    e = '{0, 3, 7, 8, 4, 5, 6};
    `checka(na, e);
    nba_done = 1;
  end

  // Test: a packed value streamed into such a slice, of a value known only at run time
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned d[6:0];
    byte unsigned ed[6:0];
    bit [23:0] w;
    Cls c;
    if (!$value$plusargs("W=%h", w)) w = 24'h030708;
    a = '{0, 1, 2, 3, 4, 5, 6};
    {>>{a[a[1]+:3]}} = w;
    e = '{0, 3, 7, 8, 4, 5, 6};
    `checka(a, e);
    a = '{0, 1, 2, 3, 4, 5, 6};
    c = new;
    c.pos = 1;
    {>>{a[c.pos+:3]}} = w;
    `checka(a, e);
    d = '{6, 5, 4, 3, 2, 1, 0};
    w += 24'h01fb00;
    {>>{d[d[3]-:3]}} = w;
    ed = '{6, 5, 4, 5, 2, 8, 0};
    `checka(d, ed);
  end

  // Test: a stream with an intra-assignment delay reads the value before the delay and the
  // position after it
  bit sdly_done = 0;
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    bit [23:0] w;
    if (!$value$plusargs("W=%h", w)) w = 24'h050109;
    a = '{0, 1, 2, 3, 4, 5, 6};
    fork
      {>>{a[a[1]+:3]}} = #2 w;
      #1 begin
        a[1] = 0;
        w = 24'h0a0b0c;
      end
    join
    e = '{5, 1, 9, 3, 4, 5, 6};
    `checka(a, e);
    sdly_done = 1;
  end

  // Test: a fixed-size array streamed on both sides into such a slice, writing its last element
  // with the value it holds, and a narrower packed value streamed into such a slice
  initial begin
    byte unsigned a[0:6];
    byte unsigned e[0:6];
    byte unsigned row[0:1];
    bit [23:0] w;
    if (!$value$plusargs("W=%h", w)) w = 24'h030708;
    a = '{0, 1, 2, 3, 4, 5, 6};
    row[0] = 0;
    row[1] = a[2];
    {>>{a[a[1]+:2]}} = {>>{row}};
    e = '{0, 0, 2, 3, 4, 5, 6};
    `checka(a, e);
    a = '{0, 1, 2, 3, 4, 5, 6};
    a[a[1]+:2] = {>>{w[23:16]}};
    e = '{0, 3, 0, 3, 4, 5, 6};
    `checka(a, e);
  end

  // Test: the right side reads the target through another handle, or through a 'ref' argument
  task automatic shift_through(ref int x[0:6], ref int y[0:6]);
    x[1+:3] = y[0+:3];
  endtask
  initial begin
    int a[0:6];
    int e[0:6];
    Cls c;
    Cls c2;
    c = new;
    c2 = c;
    c.a = '{0, 1, 2, 3, 4, 5, 6};
    c.a[1+:3] = c2.a[0+:3];
    e = '{0, 0, 1, 2, 4, 5, 6};
    `checka(c.a, e);
    a = '{0, 1, 2, 3, 4, 5, 6};
    shift_through(a, a);
    `checka(a, e);
  end

  // Test: non-inlined class tasks writing through a 'ref' argument at a position read from the
  // static field it refers to, writing the field at a position read through the argument, and
  // writing through one of two arguments referring to the same array
  initial begin
    int a[0:6];
    int e[0:6];
    e = '{0, 3, 7, 8, 4, 5, 6};
    Pos::sa = '{0, 1, 2, 3, 4, 5, 6};
    Pos::set_ref_field(Pos::sa);
    `checka(Pos::sa, e);
    Pos::sa = '{0, 1, 2, 3, 4, 5, 6};
    Pos::set_field_ref(Pos::sa);
    `checka(Pos::sa, e);
    a = '{0, 1, 2, 3, 4, 5, 6};
    Pos::set_ref_ref(a, a);
    `checka(a, e);
  end

  // Test: indices of outer dimensions, of structure arrays and of class handle arrays that read the
  // element written
  initial begin
    int m[0:3][0:3];
    int em[0:3][0:3];
    int rows[0:1][0:3];
    int t3[0:1][0:2][0:3];
    int et3[0:1][0:2][0:3];
    s_t sa[0:5];
    int es[0:3];
    Cls h[0:2];
    int eh[0:6];
    m = '{'{0, 0, 0, 0}, '{1, 0, 5, 5}, '{2, 2, 2, 2}, '{3, 3, 3, 3}};
    m[m[1][0]][m[1][1]+:2] = '{3, 2};
    em = '{'{0, 0, 0, 0}, '{3, 2, 5, 5}, '{2, 2, 2, 2}, '{3, 3, 3, 3}};
    `checka(m, em);
    m = '{'{0, 0, 0, 0}, '{1, 0, 0, 0}, '{2, 2, 2, 2}, '{3, 3, 3, 3}};
    rows = '{'{2, 9, 9, 9}, '{8, 8, 8, 8}};
    m[m[1][0]+:2] = rows;
    em = '{'{0, 0, 0, 0}, '{2, 9, 9, 9}, '{8, 8, 8, 8}, '{3, 3, 3, 3}};
    `checka(m, em);
    t3 = '{
        '{'{0, 1, 0, 0}, '{5, 5, 5, 5}, '{6, 6, 6, 6}},
        '{'{7, 7, 7, 7}, '{8, 8, 8, 8}, '{9, 9, 9, 9}}
    };
    t3[0][t3[0][0][0]][t3[0][0][1]+:2] = '{2, 3};
    et3 = '{
        '{'{0, 2, 3, 0}, '{5, 5, 5, 5}, '{6, 6, 6, 6}},
        '{'{7, 7, 7, 7}, '{8, 8, 8, 8}, '{9, 9, 9, 9}}
    };
    `checka(t3, et3);
    foreach (sa[i]) sa[i].arr = '{i, i, i, i};
    sa[1].arr = '{1, 7, 7, 7};
    sa[sa[1].arr[0]].arr[0+:2] = '{5, 6};
    es = '{5, 6, 7, 7};
    `checka(sa[1].arr, es);
    es = '{5, 5, 5, 5};
    `checka(sa[5].arr, es);
    foreach (h[i]) begin
      h[i] = new;
      foreach (h[i].a[j]) h[i].a[j] = 10 * i + j;
    end
    h[h[0].a[0]].a = '{2, 91, 92, 93, 94, 95, 96};
    eh = '{2, 91, 92, 93, 94, 95, 96};
    `checka(h[0].a, eh);
    eh = '{20, 21, 22, 23, 24, 25, 26};
    `checka(h[2].a, eh);
  end

  // Test: a delayed assignment checks the range of the position it reads when it resumes, also
  // after an event control, for an outer index, and for a position that needs no range check
  bit tdone[4];
  initial begin
    int a[0:6];
    int e[0:6];
    a = '{0, 9, 2, 3, 4, 5, 6};
    fork
      a[a[1]+:3] = #2 '{2, 7, 8};
      #1 a[1] = 1;
    join
    e = '{0, 2, 7, 8, 4, 5, 6};
    `checka(a, e);
    tdone[0] = 1;
  end
  event ev;
  initial begin
    int a[0:6];
    int e[0:6];
    a = '{0, 1, 2, 3, 4, 5, 6};
    fork
      a[a[1]+:3] = @(ev) '{5, 1, 9};
      #1 begin
        a[1] = 0;
        ->ev;
      end
    join
    e = '{5, 1, 9, 3, 4, 5, 6};
    `checka(a, e);
    tdone[1] = 1;
  end
  initial begin
    int m[0:3][0:3];
    int em[0:3][0:3];
    m = '{'{0, 0, 0, 0}, '{1, 2, 5, 5}, '{2, 2, 2, 2}, '{3, 3, 3, 3}};
    fork
      m[m[1][0]][m[1][1]+:2] = #2 '{3, 2};
      #1 m[1][1] = 0;
    join
    em = '{'{0, 0, 0, 0}, '{3, 2, 5, 5}, '{2, 2, 2, 2}, '{3, 3, 3, 3}};
    `checka(m, em);
    tdone[2] = 1;
  end
  initial begin
    byte unsigned b[0:257];
    byte unsigned e[0:4];
    foreach (b[i]) b[i] = 8'(i);
    fork
      b[b[1]+:3] = #2 '{5, 1, 9};
      #1 b[1] = 0;
    join
    e = '{5, 1, 9, 3, 4};
    `checka(b[0+:5], e);
    tdone[3] = 1;
  end

  // Test: a constant position, and a position held in another variable
  initial begin
    int a[0:6];
    int e[0:6];
    int q[$];
    int start;
    a = '{0, 1, 2, 3, 4, 5, 6};
    q = '{3, 7, 8};
    a[1+:3] = q;
    e = '{0, 3, 7, 8, 4, 5, 6};
    `checka(a, e);
    a = '{0, 1, 2, 3, 4, 5, 6};
    start = a[1];
    a[start+:3] = q;
    `checka(a, e);
  end

  initial begin
    #4;
    `checkd(dly_done, 1);
    `checkd(nba_done, 1);
    `checkd(sdly_done, 1);
    foreach (tdone[i]) `checkd(tdone[i], 1);
  end
endmodule
