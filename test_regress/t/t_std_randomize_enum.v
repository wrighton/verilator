// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// std::randomize() without constraints gives enums only their values (IEEE 1800-2023 18.12,
// 6.19), also as the elements of arrays and the rand members of unpacked structs

typedef enum bit [3:0] {
  X = 3,
  Y = 9,
  Z = 12
} sparse_e;

typedef enum bit [1:0] {
  A,
  B,
  C,
  D
} dense_e;

typedef enum bit [2:0] {ONLY = 5} one_e;

typedef enum bit [79:0] {
  W0 = 80'h1,
  W1 = 80'hffff_0000_0000_0000_0001,
  W2 = 80'h8000_0000_0000_0000_0000
} wide_e;

typedef enum int {
  N = -5,
  P = 7,
  Q = -100
} signed_e;

typedef struct {
  rand sparse_e e;
  rand signed_e s;
} inner_t;

typedef struct {
  rand sparse_e e;
  sparse_e fixed;
  rand inner_t inner;
  rand sparse_e arr[2];
} outer_t;

class Obj;
  rand sparse_e e;
endclass

module t;
  sparse_e se;
  dense_e de;
  one_e oe;
  wide_e we;
  signed_e ne;
  sparse_e fa[4];
  sparse_e da[];
  sparse_e qa[$];
  sparse_e aa[int];
  sparse_e [2:0] pa;
  sparse_e [1:0] upa[2];
  outer_t st;
  outer_t sta[2];
  int seen_s[3];
  int seen_d[4];
  int seen_w[3];
  int seen_n[3];
  int ok;
  Obj obj;

  function automatic bit is_sparse(sparse_e v);
    return v inside {X, Y, Z};
  endfunction

  initial begin
    da = new[3];
    repeat (2) qa.push_back(X);
    aa[-7] = X;
    aa[42] = X;
    st.fixed = Y;
    obj = new;
    obj.e.rand_mode(0);
    repeat (600) begin
      ok = std::randomize(se, de, oe, we, ne);
      `checkd(ok, 1);
      `checkd(is_sparse(se), 1);
      `checkd(oe, ONLY);
      `checkd(we inside {W0, W1, W2}, 1);
      `checkd(ne inside {N, P, Q}, 1);
      seen_s[se == X ? 0 : se == Y ? 1 : 2]++;
      seen_d[de]++;
      seen_w[we == W0 ? 0 : we == W1 ? 1 : 2]++;
      seen_n[ne == N ? 0 : ne == P ? 1 : 2]++;
    end
    // Uniform over the values: 200 expected of each, a deviation of 50 is over four sigmas
    foreach (seen_s[i]) `checkd(seen_s[i] > 150 && seen_s[i] < 250, 1);
    foreach (seen_d[i]) `checkd(seen_d[i] > 100 && seen_d[i] < 200, 1);
    foreach (seen_w[i]) `checkd(seen_w[i] > 150 && seen_w[i] < 250, 1);
    foreach (seen_n[i]) `checkd(seen_n[i] > 150 && seen_n[i] < 250, 1);

    // Arrays of enums, unpacked and packed
    repeat (50) begin
      ok = std::randomize(fa, da, qa, aa, pa, upa);
      `checkd(ok, 1);
      foreach (fa[i]) `checkd(is_sparse(fa[i]), 1);
      foreach (da[i]) `checkd(is_sparse(da[i]), 1);
      foreach (qa[i]) `checkd(is_sparse(qa[i]), 1);
      foreach (aa[i]) `checkd(is_sparse(aa[i]), 1);
      foreach (pa[i]) `checkd(is_sparse(pa[i]), 1);
      foreach (upa[i, j]) `checkd(is_sparse(upa[i][j]), 1);
    end
    `checkd(da.size(), 3);
    `checkd(qa.size(), 2);
    `checkd(aa.size(), 2);

    // Rand members of unpacked structs, also nested and in arrays; the others keep their value
    repeat (50) begin
      ok = std::randomize(st, sta);
      `checkd(ok, 1);
      `checkd(is_sparse(st.e), 1);
      `checkd(st.fixed, Y);
      `checkd(is_sparse(st.inner.e), 1);
      `checkd(st.inner.s inside {N, P, Q}, 1);
      foreach (st.arr[i]) `checkd(is_sparse(st.arr[i]), 1);
      foreach (sta[i]) `checkd(is_sparse(sta[i].e) && is_sparse(sta[i].inner.e), 1);
    end

    // A rand member of an object as an argument, whatever its rand_mode
    repeat (50) begin
      ok = std::randomize(obj.e);
      `checkd(ok, 1);
      `checkd(is_sparse(obj.e), 1);
    end

    // With constraints, as before
    repeat (50) begin
      ok = std::randomize(se) with {se != X;};
      `checkd(ok, 1);
      `checkd(se inside {Y, Z}, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
