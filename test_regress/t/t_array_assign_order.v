// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// Unpacked arrays assigned to reversed arrays at run time, by the left-to-right
// order of their elements (IEEE 1800-2023 7.6)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef int be_t[0:3];
typedef int le_t[3:0];

module sub (
    input le_t le,
    output le_t le_o
);
  assign le_o = '{30, 31, 32, 33};
  function automatic int left();
    return le[3];
  endfunction
endmodule

// A class method taking an argument of reversed rows, outside the module so that the module's
// code stays in the root files the driver reads
class RowTaker;
  function int take(int a[][1:0]);
    return a[0][1];
  endfunction
endclass

module t;
  // Values not known when verilating
  be_t be = '{
      $urandom_range(10, 10),
      $urandom_range(11, 11),
      $urandom_range(12, 12),
      $urandom_range(13, 13)
  };
  bit sel = $urandom_range(1, 1) == 1;

  // Assignment
  initial begin
    le_t le;
    le = be;
    `checkd(le[3], 10);
    `checkd(le[0], 13);
  end

  // Conditional of reversed operands
  initial begin
    le_t zero;
    le_t le_cond;
    zero = '{default: 0};
    le_cond = sel ? be : zero;
    `checkd(le_cond[3], 10);
    le_cond = !sel ? zero : be;
    `checkd(le_cond[0], 13);
  end

  // Function argument, and an element of it selected by a variable index
  function automatic int f_arg(le_t a);
    return a[3];
  endfunction
  function automatic int f_sel(le_t a, int k);
    return a[k];
  endfunction
  initial begin
    `checkd(f_arg(be), 10);
    `checkd(f_sel(be, $urandom_range(3, 3)), 10);
    `checkd(f_sel(be, $urandom_range(1, 1)), 12);
  end

  // Output and inout task arguments
  task automatic t_out(output le_t o);
    o = '{20, 21, 22, 23};
  endtask
  task automatic t_inout(inout le_t a);
    a[3] += 100;
  endtask
  initial begin
    be_t be_o;
    be_t be_io;
    t_out(be_o);
    `checkd(be_o[0], 20);
    `checkd(be_o[3], 23);
    be_io = be;
    t_inout(be_io);
    `checkd(be_io[0], 110);
    `checkd(be_io[3], 13);
  end

  // Pattern elements and members
  initial begin
    be_t be_b;
    int pe[2][3:0];
    struct {
      int a[3:0];
      int b;
    } sv;
    for (int i = 0; i < 4; ++i) be_b[i] = 50 + $urandom_range(i, i);
    pe = '{be, be};
    `checkd(pe[1][3], 10);
    `checkd(pe[1][0], 13);
    sv = '{a: be, b: 1};
    `checkd(sv.a[3], 10);
    `checkd(sv.a[0], 13);
    pe = '{1: be, 0: be_b};
    `checkd(pe[1][3], 10);
    `checkd(pe[0][3], 50);
    `checkd(pe[0][0], 53);
  end

  // Declaration with an initial value
  initial begin
    automatic le_t le_decl = be;
    `checkd(le_decl[3], 10);
  end

  // Nonblocking assignment, checked after it took effect
  initial begin
    le_t le_nba;
    le_nba <= be;
    #1;
    `checkd(le_nba[3], 10);
    `checkd(le_nba[0], 13);
  end

  // A slice
  initial begin
    int le_s[1:0];
    le_s = be[0:1];
    `checkd(le_s[1], 10);
    `checkd(le_s[0], 11);
    `checkd(le_s == be[0:1], 1'b1);
  end

  // Elements of an associative array, a dynamic array and a queue
  initial begin
    le_t aa[int];
    le_t da[];
    le_t q[$];
    aa[1] = be;
    `checkd(aa[1][3], 10);
    da = new[1];
    da[0] = be;
    `checkd(da[0][3], 10);
    q.push_back(be);
    `checkd(q[0][3], 10);
    q = {q, be};
    `checkd(q[1][3], 10);
    da = {da, be};
    `checkd(da[1][3], 10);
  end

  // A dynamic array or a queue takes elements in left-to-right order
  function automatic int f_dyn(int a[]);
    return a[0];
  endfunction
  function automatic int f_queue(int a[$]);
    return a[0];
  endfunction
  function automatic string f_strs(string a[]);
    return a[0];
  endfunction
  initial begin
    le_t le;
    int d[];
    int q[$];
    int qb[$:7];
    int le2[2:1][1:0];
    int d2[][0:1];
    string ls[2:1];
    string ds[];
    le = be;
    d = le;
    `checkd(d[0], 10);
    `checkd(d[3], 13);
    q = le;
    `checkd(q[0], 10);
    `checkd(q[3], 13);
    qb = le;
    `checkd(qb[0], 10);
    d = be;
    `checkd(d[0], 10);
    d = new[5](le);
    `checkd(d[0], 10);
    `checkd(d[3], 13);
    `checkd(d[4], 0);
    q = {le};
    `checkd(q[0], 10);
    d = {be, le};
    `checkd(d[3], 13);
    `checkd(d[4], 10);
    `checkd(f_dyn(le), 10);
    `checkd(f_queue(le), 10);
    for (int i = 1; i <= 2; ++i)
      for (int j = 0; j <= 1; ++j) le2[i][j] = 10 * i + j + $urandom_range(0, 0);
    d2 = le2;
    `checkd(d2[0][0], 21);
    `checkd(d2[1][1], 10);
    ls[2] = "left";
    ls[1] = "right";
    ds = ls;
    `checks(ds[0], "left");
    `checks(f_strs(ls), "left");
  end

  // So do the rows of a dynamic array or a queue, also below another dynamic dimension or a
  // fixed-size one
  typedef int up_t[0:1];
  typedef int down_t[1:0];
  typedef up_t ups_t[];
  typedef down_t downs_t[];
  initial begin
    int d[][0:1];
    int q[$][0:1];
    int td[][1:0];
    int tq[$][1:0];
    int dd[][0:1][0:2];
    int tdd[$][1:0][2:0];
    int nest[][][0:1];
    int tnest[$][][1:0];
    ups_t cells[][0:1];
    downs_t tcells[$][1:0];
    d = new[2];
    foreach (d[i, j]) d[i][j] = i * 10 + j + $urandom_range(0, 0);
    td = d;
    `checkd(td[0][1], 0);
    `checkd(td[0][0], 1);
    `checkd(td[1][1], 10);
    tq = d;
    `checkd(tq[1][0], 11);
    q = d;
    td = q;
    `checkd(td[1][1], 10);
    tq = q;
    `checkd(tq[0][0], 1);
    dd = new[1];
    foreach (dd[i, j, k]) dd[i][j][k] = j * 10 + k + 1;
    tdd = dd;
    foreach (dd[i, j, k]) `checkd(tdd[i][1-j][2-k], dd[i][j][k]);
    nest = new[1];
    nest[0] = new[2];
    foreach (nest[0][j]) nest[0][j] = '{j * 10 + 1, j * 10 + 2};
    tnest = nest;
    `checkd(tnest[0][1][1], 11);
    `checkd(tnest[0][1][0], 12);
    cells = new[1];
    cells[0][0] = new[1];
    cells[0][1] = new[1];
    cells[0][0][0] = '{31, 42};
    cells[0][1][0] = '{55, 76};
    tcells = cells;
    `checkd(tcells[0][1][0][1], 31);
    `checkd(tcells[0][1][0][0], 42);
    `checkd(tcells[0][0][0][1], 55);
    `checkd(tcells[0][0][0][0], 76);
  end
  // Also where the slowest dimension of only one is a fixed-size array, or a row is reversed
  // only below a dimension in the same direction, and equality compares them by position
  initial begin
    int f3[0:1][][0:1];
    int q3[$][][1:0];
    int q4[$][][0:1];
    int f4[0:1][][1:0];
    int f5[1:0][][1:0];
    int c3[][0:1][0:2];
    int g3[][0:1][2:0];
    int e3[0:1][][1:0];
    bit eq;
    foreach (f3[i]) begin
      f3[i] = new[1];
      f3[i][0] = '{i * 10 + 1, i * 10 + 2 + $urandom_range(0, 0)};
    end
    q3 = f3;
    `checkd(q3[0][0][1], 1);
    `checkd(q3[1][0][0], 12);
    q4.push_back(f3[0]);
    q4.push_back(f3[1]);
    f4 = q4;
    `checkd(f4[0][0][1], 1);
    `checkd(f4[1][0][0], 12);
    f5 = q4;
    `checkd(f5[1][0][1], 1);
    `checkd(f5[0][0][0], 12);
    c3 = new[1];
    foreach (c3[i, j, k]) c3[i][j][k] = j * 10 + k + 1;
    g3 = c3;
    foreach (c3[i, j, k]) `checkd(g3[i][j][2-k], c3[i][j][k]);
    e3 = f3;
    eq = e3 == f3;
    `checkd(eq, 1);
    e3[1][0][0] = 0;
    eq = e3 == f3;
    `checkd(eq, 0);
  end
  // An equality converts such an operand once, however many elements it has, and evaluates
  // each side once
  typedef int fixed_ups_t[0:1][][0:1];
  typedef int fixed_downs_t[0:1][][1:0];
  int n_left = 0;
  int n_right = 0;
  function automatic fixed_downs_t left_rows(fixed_downs_t a);
    ++n_left;
    return a;
  endfunction
  function automatic fixed_ups_t right_rows(fixed_ups_t a);
    ++n_right;
    return a;
  endfunction
  initial begin
    int fa[0:1][][0:1];
    int fb[0:1][][1:0];
    int ma[0:1023][][0:1];
    int mb[0:1023][][1:0];
    bit eq;
    foreach (fa[i]) begin
      fa[i] = new[1];
      fa[i][0] = '{i * 10 + 1, i * 10 + 2};
    end
    fb = fa;
    eq = fb == fa;
    `checkd(eq, 1);
    eq = fb != fa;
    `checkd(eq, 0);
    eq = fb === fa;
    `checkd(eq, 1);
    eq = fb !== fa;
    `checkd(eq, 0);
    fb[0][0] = '{2, 1};
    eq = fb == fa;
    `checkd(eq, 0);
    eq = fb != fa;
    `checkd(eq, 1);
    fb = fa;
    eq = left_rows(fb) == right_rows(fa);
    `checkd(n_left, 1);
    `checkd(n_right, 1);
    `checkd(eq, 1);
    eq = left_rows(fb) != right_rows(fa);
    `checkd(n_left, 2);
    `checkd(n_right, 2);
    `checkd(eq, 0);
    foreach (ma[i]) begin
      ma[i] = new[1];
      ma[i][0] = '{i, i + 7};
    end
    mb = ma;
    eq = mb == ma;
    `checkd(eq, 1);
    mb[1023][0][0] = 0;
    eq = mb == ma;
    `checkd(eq, 0);
    // Each comparison converts afresh, and one not evaluated evaluates neither side
    fa[1][0][0] = 12;
    eq = fb == fa;
    `checkd(eq, 0);
    fa[1][0][0] = 11;
    eq = fb == fa;
    `checkd(eq, 1);
    eq = (n_left > 99) && (left_rows(fb) == right_rows(fa));
    `checkd(n_left, 2);
    `checkd(n_right, 2);
    `checkd(eq, 0);
    // Rows of different numbers, and none
    fa[0] = new[0];
    fa[1] = new[2];
    fa[1][1] = '{31, 32};
    fb = fa;
    eq = fb == fa;
    `checkd(eq, 1);
    fb[1] = new[1];
    eq = fb == fa;
    `checkd(eq, 0);
  end
  // Rows below a bounded queue that is itself an element are not yet converted
  typedef int bounded_t[$:2][1:0];
  initial begin
    int ba[][$:2][0:1];
    int bb[][$:2][1:0];
    int bq[$][$:2][0:1];
    int bqb[$][$:2][1:0];
    bounded_t bt[];
    ba = new[1];
    ba[0] = '{'{11, 12}};
    bb = ba;
    `checkd(bb[0].size(), 1);
    bqb = ba;
    `checkd(bqb[0].size(), 1);
    bt = ba;
    `checkd(bt[0].size(), 1);
    bq.push_back(ba[0]);
    bqb = bq;
    `checkd(bqb[0].size(), 1);
  end

  // So do the rows of an input argument
  function automatic int f_rows(down_t a[]);
    return a[0][1];
  endfunction
  function int f_static_rows(down_t a[$]);
    return a[1][1];
  endfunction
  task automatic t_rows(input down_t a[$], output int first);
    first = a[0][1];
  endtask
  function automatic int f_fixed_rows(down_t a[1:0]);
    return a[1][1];
  endfunction
  typedef down_t downq_t[$];
  function automatic downq_t f_pass(downq_t x);
    return x;
  endfunction
  task automatic t_grow(inout down_t a[$]);
    a.push_back('{7, 7});
  endtask
  initial begin
    up_t d[];
    up_t q[$];
    up_t fx[0:1];
    int first;
    downq_t passed;
    RowTaker taker;
    taker = new;
    d = new[2];
    foreach (d[i, j]) d[i][j] = i * 10 + j + $urandom_range(0, 0);
    q = d;
    fx[0] = d[0];
    fx[1] = d[1];
    `checkd(f_rows(d), 0);
    `checkd(f_rows(q), 0);
    `checkd(f_static_rows(d), 10);
    t_rows(q, first);
    `checkd(first, 0);
    `checkd(f_fixed_rows(fx), 0);
    `checkd(taker.take(d), 0);
    passed = f_pass(q);
    `checkd(passed[0][1], 0);
    `checkd(passed[0][0], 1);
    // An inout argument the task changes is copied back
    t_grow(q);
    `checkd(q.size(), 3);
    `checkd(q[0][1], 1);
    `checkd(q[2][0], 7);
  end

  // Return value
  function automatic le_t f_ret();
    return be;
  endfunction
  initial begin
    le_t le_r;
    le_r = f_ret();
    `checkd(le_r[3], 10);
    `checkd(le_r[0], 13);
  end

  // Arrays of arrays, reversed in both, or only one level
  initial begin
    int be2[0:1][0:2];
    int le2[1:0][2:0];
    int outer[1:0][0:2];
    int inner[0:1][2:0];
    for (int i = 0; i < 2; ++i)
    for (int j = 0; j < 3; ++j) be2[i][j] = 10 * i + j + $urandom_range(0, 0);
    le2 = be2;
    `checkd(le2[1][2], 0);
    `checkd(le2[0][0], 12);
    `checkd(le2 == be2, 1'b1);
    outer = be2;
    `checkd(outer[1][0], 0);
    `checkd(outer[0][2], 12);
    inner = be2;
    `checkd(inner[0][2], 0);
    `checkd(inner[1][0], 12);
  end

  // Reversed in some dimensions only, the innermost included
  initial begin
    int be5[0:1][0:2][0:1][0:1][0:2];
    int mix5[0:1][2:0][0:1][0:1][2:0];
    for (int a = 0; a < 2; ++a)
    for (int b = 0; b < 3; ++b)
    for (int c = 0; c < 2; ++c)
    for (int d = 0; d < 2; ++d)
    for (int e = 0; e < 3; ++e)
    be5[a][b][c][d][e] = $urandom_range(10000 * a + 1000 * b + 100 * c + 10 * d + e,
                                        10000 * a + 1000 * b + 100 * c + 10 * d + e);
    mix5 = be5;
    for (int a = 0; a < 2; ++a)
    for (int b = 0; b < 3; ++b)
    for (int c = 0; c < 2; ++c)
    for (int d = 0; d < 2; ++d)
    for (int e = 0; e < 3; ++e) `checkd(mix5[a][2-b][c][d][2-e], be5[a][b][c][d][e]);
  end

  // Continuous assignment, and input and output port, checked after they took effect
  le_t le_w;
  be_t be_out;
  assign le_w = be;
  sub u_sub (
      .le(be),
      .le_o(be_out)
  );
  initial begin
    #1;
    `checkd(le_w[3], 10);
    `checkd(le_w[0], 13);
    `checkd(be == le_w, 1'b1);
    `checkd(u_sub.left(), 10);
    `checkd(be_out[0], 30);
    `checkd(be_out[3], 33);
  end

  // Equality, by the left-to-right order of elements (IEEE 1800-2023 7.4.6)
  initial begin
    le_t le;
    le = be;
    `checkd(le == be, 1'b1);
    `checkd(le === be, 1'b1);
    `checkd(le != be, 1'b0);
    // The same values at the same offsets, but in reverse left-to-right order
    le = '{13, 12, 11, 10};
    `checkd(le == be, 1'b0);
  end

  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
