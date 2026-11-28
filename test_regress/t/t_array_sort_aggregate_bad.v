// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls;
endclass

interface ifc;
endinterface

module t;
  typedef struct {
    int k;
    int s[2];
  } st_t;
  st_t fs[3];
  st_t qs[$];
  st_t ds[];
  typedef union {
    int i;
    bit [31:0] b;
  } un_t;
  un_t fu[3];
  int fa[3][2];
  int qa[$][2];
  int da[][2];
  int fq[3][$];
  int qq[$][$];
  int dq[][$];
  int fi[3];
  int wk[*];
  typedef int w_t [*];
  w_t fw[3];
  int ww[3] [*];
  int fe[3][string];
  event fv[2];
  Cls hk;
  chandle fc[4];
  chandle qc[$];
  Cls fh[3];
  Cls dh[];
  virtual ifc vi[2];
  initial begin
    // Only integral, real and string values have relational operators (IEEE 1800-2023 7.12.2)
    fs.sort;
    qs.rsort;
    ds.sort;
    fa.rsort;
    qa.sort;
    da.rsort;
    fq.sort;
    qq.rsort;
    dq.sort;
    fs.rsort with (item);
    fu.rsort;
    fe.sort;
    fw.rsort;
    ww.rsort;
    ww.rsort with (item);
    fv.sort;
    fc.rsort;
    qc.sort;
    fh.sort;
    dh.rsort;
    vi.sort;
    // Nor are other values keys
    qs.sort with (item.s);
    fa.rsort(x) with (x);
    fi.rsort with (wk);
    fi.sort with (hk);
  end
endmodule
