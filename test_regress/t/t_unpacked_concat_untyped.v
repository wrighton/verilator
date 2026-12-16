// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An assignment pattern without a type as an unpacked array concatenation item is taken as
// its typed equivalent where it was accepted (IEEE 1800-2023 10.10)

module t;
  typedef int aq_int_t[$];
  typedef int ad_int_t[];
  typedef enum {A, B, C} e_t;
  typedef e_t aq_enum_t[$];
  typedef e_t ad_enum_t[];
  typedef struct {int a; int b;} s_t;
  typedef s_t aq_struct_t[$];
  typedef s_t ad_struct_t[];
  typedef logic [1:0][7:0] pa_t;
  typedef pa_t aq_packed_t[$];
  typedef pa_t ad_packed_t[];
  typedef struct packed {logic [7:0] a; logic [7:0] b;} ps_t;
  typedef ps_t aq_packedstruct_t[$];
  typedef ps_t ad_packedstruct_t[];
  typedef int iq_t[$];
  typedef iq_t aq_qq_t[$];
  typedef iq_t ad_qq_t[];
  typedef int pa2_t[2];
  typedef pa2_t aq_fixedelem_t[$];
  typedef pa2_t ad_fixedelem_t[];
  typedef int da_t[];
  typedef da_t aq_dynelem_t[$];
  typedef da_t ad_dynelem_t[];

  initial begin
    begin  // int queue multi_pat_first
      aq_int_t r;
      aq_int_t rs;
      r = {'{4, 5}, 3};
      rs = {aq_int_t'{4, 5}, 3};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h4);
      `checkh(r[1], 'h5);
      `checkh(r[2], 'h3);
    end
    begin  // int queue multi_pat_last
      aq_int_t r;
      aq_int_t rs;
      r = {3, '{4, 5}};
      rs = {3, aq_int_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h3);
      `checkh(r[1], 'h4);
      `checkh(r[2], 'h5);
    end
    begin  // int queue multi_two_pats
      aq_int_t r;
      aq_int_t rs;
      r = {'{4, 5}, '{6, 7}};
      rs = {aq_int_t'{4, 5}, aq_int_t'{6, 7}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 4);
      `checkh(r[0], 'h4);
      `checkh(r[1], 'h5);
      `checkh(r[2], 'h6);
      `checkh(r[3], 'h7);
    end
    begin  // int dyn multi_pat_first
      ad_int_t r;
      ad_int_t rs;
      r = {'{4, 5}, 3};
      rs = {ad_int_t'{4, 5}, 3};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h4);
      `checkh(r[1], 'h5);
      `checkh(r[2], 'h3);
    end
    begin  // int dyn multi_pat_last
      ad_int_t r;
      ad_int_t rs;
      r = {3, '{4, 5}};
      rs = {3, ad_int_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h3);
      `checkh(r[1], 'h4);
      `checkh(r[2], 'h5);
    end
    begin  // int dyn multi_two_pats
      ad_int_t r;
      ad_int_t rs;
      r = {'{4, 5}, '{6, 7}};
      rs = {ad_int_t'{4, 5}, ad_int_t'{6, 7}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 4);
      `checkh(r[0], 'h4);
      `checkh(r[1], 'h5);
      `checkh(r[2], 'h6);
      `checkh(r[3], 'h7);
    end
    begin  // enum queue multi_pat_first
      aq_enum_t r;
      aq_enum_t rs;
      r = {'{A, C}, B};
      rs = {aq_enum_t'{A, C}, B};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h0);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h1);
    end
    begin  // enum queue multi_pat_last
      aq_enum_t r;
      aq_enum_t rs;
      r = {B, '{A, C}};
      rs = {B, aq_enum_t'{A, C}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h0);
      `checkh(r[2], 'h2);
    end
    begin  // enum queue multi_two_pats
      aq_enum_t r;
      aq_enum_t rs;
      r = {'{A, C}, '{B, A}};
      rs = {aq_enum_t'{A, C}, aq_enum_t'{B, A}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 4);
      `checkh(r[0], 'h0);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h1);
      `checkh(r[3], 'h0);
    end
    begin  // enum dyn multi_pat_first
      ad_enum_t r;
      ad_enum_t rs;
      r = {'{A, C}, B};
      rs = {ad_enum_t'{A, C}, B};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h0);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h1);
    end
    begin  // enum dyn multi_pat_last
      ad_enum_t r;
      ad_enum_t rs;
      r = {B, '{A, C}};
      rs = {B, ad_enum_t'{A, C}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h0);
      `checkh(r[2], 'h2);
    end
    begin  // enum dyn multi_two_pats
      ad_enum_t r;
      ad_enum_t rs;
      r = {'{A, C}, '{B, A}};
      rs = {ad_enum_t'{A, C}, ad_enum_t'{B, A}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 4);
      `checkh(r[0], 'h0);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h1);
      `checkh(r[3], 'h0);
    end
    begin  // struct queue single
      aq_struct_t r;
      aq_struct_t rs;
      r = {'{1, 2}};
      rs = {s_t'{1, 2}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh(r[i].a, rs[i].a);
        `checkh(r[i].b, rs[i].b);
      end
      `checkh(r.size(), 1);
      `checkh(r[0].a, 1);
      `checkh(r[0].b, 2);
    end
    begin  // struct dyn single
      ad_struct_t r;
      ad_struct_t rs;
      r = {'{1, 2}};
      rs = {s_t'{1, 2}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh(r[i].a, rs[i].a);
        `checkh(r[i].b, rs[i].b);
      end
      `checkh(r.size(), 1);
      `checkh(r[0].a, 1);
      `checkh(r[0].b, 2);
    end
    begin  // packed queue single
      aq_packed_t r;
      aq_packed_t rs;
      r = {'{8'h1, 8'h2}};
      rs = {pa_t'{8'h1, 8'h2}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 1);
      `checkh(r[0], 'h102);
    end
    begin  // packed queue multi_pat_first
      aq_packed_t r;
      aq_packed_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{8'h1, 8'h2}, 16'h0304};
      rs = {aq_packed_t'{8'h1, 8'h2}, 16'h0304};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h304);
    end
    begin  // packed queue multi_pat_last
      aq_packed_t r;
      aq_packed_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {16'h0304, '{8'h1, 8'h2}};
      rs = {16'h0304, aq_packed_t'{8'h1, 8'h2}};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h304);
      `checkh(r[1], 'h1);
      `checkh(r[2], 'h2);
    end
    begin  // packed queue multi_two_pats
      aq_packed_t r;
      aq_packed_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{8'h1, 8'h2}, '{8'h5, 8'h6}};
      rs = {aq_packed_t'{8'h1, 8'h2}, aq_packed_t'{8'h5, 8'h6}};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 4);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h5);
      `checkh(r[3], 'h6);
    end
    begin  // packed dyn single
      ad_packed_t r;
      ad_packed_t rs;
      r = {'{8'h1, 8'h2}};
      rs = {pa_t'{8'h1, 8'h2}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 1);
      `checkh(r[0], 'h102);
    end
    begin  // packed dyn multi_pat_first
      ad_packed_t r;
      ad_packed_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{8'h1, 8'h2}, 16'h0304};
      rs = {ad_packed_t'{8'h1, 8'h2}, 16'h0304};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h304);
    end
    begin  // packed dyn multi_pat_last
      ad_packed_t r;
      ad_packed_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {16'h0304, '{8'h1, 8'h2}};
      rs = {16'h0304, ad_packed_t'{8'h1, 8'h2}};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h304);
      `checkh(r[1], 'h1);
      `checkh(r[2], 'h2);
    end
    begin  // packed dyn multi_two_pats
      ad_packed_t r;
      ad_packed_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{8'h1, 8'h2}, '{8'h5, 8'h6}};
      rs = {ad_packed_t'{8'h1, 8'h2}, ad_packed_t'{8'h5, 8'h6}};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 4);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h5);
      `checkh(r[3], 'h6);
    end
    begin  // packedstruct queue single
      aq_packedstruct_t r;
      aq_packedstruct_t rs;
      r = {'{8'h1, 8'h2}};
      rs = {ps_t'{8'h1, 8'h2}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 1);
      `checkh(r[0], 'h102);
    end
    begin  // packedstruct queue multi_pat_first
      aq_packedstruct_t r;
      aq_packedstruct_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{8'h1, 8'h2}, 16'h0304};
      rs = {aq_packedstruct_t'{8'h1, 8'h2}, 16'h0304};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h304);
    end
    begin  // packedstruct queue multi_pat_last
      aq_packedstruct_t r;
      aq_packedstruct_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {16'h0304, '{8'h1, 8'h2}};
      rs = {16'h0304, aq_packedstruct_t'{8'h1, 8'h2}};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h304);
      `checkh(r[1], 'h1);
      `checkh(r[2], 'h2);
    end
    begin  // packedstruct queue multi_two_pats
      aq_packedstruct_t r;
      aq_packedstruct_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{8'h1, 8'h2}, '{8'h5, 8'h6}};
      rs = {aq_packedstruct_t'{8'h1, 8'h2}, aq_packedstruct_t'{8'h5, 8'h6}};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 4);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h5);
      `checkh(r[3], 'h6);
    end
    begin  // packedstruct dyn single
      ad_packedstruct_t r;
      ad_packedstruct_t rs;
      r = {'{8'h1, 8'h2}};
      rs = {ps_t'{8'h1, 8'h2}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 1);
      `checkh(r[0], 'h102);
    end
    begin  // packedstruct dyn multi_pat_first
      ad_packedstruct_t r;
      ad_packedstruct_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{8'h1, 8'h2}, 16'h0304};
      rs = {ad_packedstruct_t'{8'h1, 8'h2}, 16'h0304};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h304);
    end
    begin  // packedstruct dyn multi_pat_last
      ad_packedstruct_t r;
      ad_packedstruct_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {16'h0304, '{8'h1, 8'h2}};
      rs = {16'h0304, ad_packedstruct_t'{8'h1, 8'h2}};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 3);
      `checkh(r[0], 'h304);
      `checkh(r[1], 'h1);
      `checkh(r[2], 'h2);
    end
    begin  // packedstruct dyn multi_two_pats
      ad_packedstruct_t r;
      ad_packedstruct_t rs;
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{8'h1, 8'h2}, '{8'h5, 8'h6}};
      rs = {ad_packedstruct_t'{8'h1, 8'h2}, ad_packedstruct_t'{8'h5, 8'h6}};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), rs.size());
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r.size(), 4);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h5);
      `checkh(r[3], 'h6);
    end
    begin  // qq queue single
      aq_qq_t r;
      aq_qq_t rs;
      r = {'{4, 5}};
      rs = {iq_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 1);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
    end
    begin  // qq queue multi_pat_first
      aq_qq_t r;
      aq_qq_t rs;
      r = {'{4, 5}, iq_t'{6}};
      rs = {iq_t'{4, 5}, iq_t'{6}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 2);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
      `checkh($size(r[1]), 1);
      `checkh(r[1][0], 'h6);
    end
    begin  // qq queue multi_pat_last
      aq_qq_t r;
      aq_qq_t rs;
      r = {iq_t'{6}, '{4, 5}};
      rs = {iq_t'{6}, iq_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 2);
      `checkh($size(r[0]), 1);
      `checkh(r[0][0], 'h6);
      `checkh($size(r[1]), 2);
      `checkh(r[1][0], 'h4);
      `checkh(r[1][1], 'h5);
    end
    begin  // qq queue multi_two_pats
      aq_qq_t r;
      aq_qq_t rs;
      r = {'{4, 5}, '{7, 8}};
      rs = {iq_t'{4, 5}, iq_t'{7, 8}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 2);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
      `checkh($size(r[1]), 2);
      `checkh(r[1][0], 'h7);
      `checkh(r[1][1], 'h8);
    end
    begin  // qq dyn single
      ad_qq_t r;
      ad_qq_t rs;
      r = {'{4, 5}};
      rs = {iq_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 1);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
    end
    begin  // qq dyn multi_pat_first
      ad_qq_t r;
      ad_qq_t rs;
      r = {'{4, 5}, iq_t'{6}};
      rs = {iq_t'{4, 5}, iq_t'{6}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 2);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
      `checkh($size(r[1]), 1);
      `checkh(r[1][0], 'h6);
    end
    begin  // qq dyn multi_pat_last
      ad_qq_t r;
      ad_qq_t rs;
      r = {iq_t'{6}, '{4, 5}};
      rs = {iq_t'{6}, iq_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 2);
      `checkh($size(r[0]), 1);
      `checkh(r[0][0], 'h6);
      `checkh($size(r[1]), 2);
      `checkh(r[1][0], 'h4);
      `checkh(r[1][1], 'h5);
    end
    begin  // qq dyn multi_two_pats
      ad_qq_t r;
      ad_qq_t rs;
      r = {'{4, 5}, '{7, 8}};
      rs = {iq_t'{4, 5}, iq_t'{7, 8}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 2);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
      `checkh($size(r[1]), 2);
      `checkh(r[1][0], 'h7);
      `checkh(r[1][1], 'h8);
    end
    begin  // fixedelem queue single
      aq_fixedelem_t r;
      aq_fixedelem_t rs;
      r = {'{4, 5}};
      rs = {pa2_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 1);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
    end
    begin  // fixedelem dyn single
      ad_fixedelem_t r;
      ad_fixedelem_t rs;
      r = {'{4, 5}};
      rs = {pa2_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 1);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
    end
    begin  // dynelem queue single
      aq_dynelem_t r;
      aq_dynelem_t rs;
      r = {'{4, 5}};
      rs = {da_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 1);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
    end
    begin  // dynelem dyn single
      ad_dynelem_t r;
      ad_dynelem_t rs;
      r = {'{4, 5}};
      rs = {da_t'{4, 5}};
      `checkh(r.size(), rs.size());
      foreach (rs[i]) begin
        `checkh($size(r[i]), $size(rs[i]));
        foreach (rs[i][j]) `checkh(r[i][j], rs[i][j]);
      end
      `checkh(r.size(), 1);
      `checkh($size(r[0]), 2);
      `checkh(r[0][0], 'h4);
      `checkh(r[0][1], 'h5);
    end
    // An assignment pattern without a type as an operand of a conditional item takes the type it
    // takes as an item
    for (int k = 0; k < 2; ++k) begin
      bit sel;
      aq_int_t r;
      aq_int_t rs;
      sel = k[0];
      r = {sel ? '{1, 2} : aq_int_t'{3, 4}, 5};
      rs = {sel ? aq_int_t'{1, 2} : aq_int_t'{3, 4}, 5};
      `checkh(r.size(), 3);
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r[0], sel ? 1 : 3);
      `checkh(r[1], sel ? 2 : 4);
      `checkh(r[2], 5);
      r = {sel ? aq_int_t'{1, 2} : '{3, 4}, 5};
      `checkh(r.size(), 3);
      foreach (rs[i]) `checkh(r[i], rs[i]);
      r = {sel ? '{1, 2} : '{3, 4}, 5};
      `checkh(r.size(), 3);
      foreach (rs[i]) `checkh(r[i], rs[i]);
      r = {6, sel ? '{1, 2} : '{3, 4}};
      rs = {6, sel ? aq_int_t'{1, 2} : aq_int_t'{3, 4}};
      `checkh(r.size(), 3);
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r[0], 6);
      `checkh(r[1], sel ? 1 : 3);
      `checkh(r[2], sel ? 2 : 4);
    end
    // Also in a conditional operand of the conditional item
    for (int k = 0; k < 4; ++k) begin
      bit s1;
      bit s2;
      aq_int_t q;
      aq_int_t r;
      s1 = k[0];
      s2 = k[1];
      q = '{7, 8};
      r = {s1 ? (s2 ? '{1, 2} : q) : q, 5};
      `checkh(r.size(), 3);
      `checkh(r[0], (s1 && s2) ? 1 : 7);
      `checkh(r[1], (s1 && s2) ? 2 : 8);
      `checkh(r[2], 5);
    end
    // One that takes the element type, beside an array, is its one element
    for (int k = 0; k < 4; ++k) begin
      bit s1;
      bit s2;
      logic one;
      logic [30:0] q[$];
      logic [30:0] r[$];
      logic [0:0] b[$];
      logic [0:0] rb[$];
      int d[];
      int rd[];
      int iq[$];
      int f[2];
      bit signed [31:0] bq[$:2];
      int ri[$];
      logic [7:0] sv[$];
      struct packed {logic [7:0] f;} rp[$];
      iq_t row;
      iq_t rows[$];
      localparam bit P1 = 1'b1;
      shortint sq2[$];
      logic [7:0] qn[$];
      logic [7:0] rn[$];
      logic signed [1:0] ny;
      s1 = k[0];
      sq2 = '{-3, 4};
      qn = '{8'h90};
      s2 = k[1];
      one = 1'b1;
      q = '{7, 8};
      r = {s1 ? q : '{0: one, default: 1'b0}};
      `checkh(r.size(), s1 ? 2 : 1);
      `checkh(r[0], s1 ? 7 : 1);
      r = {s1 ? '{3: one, default: 1'b0} : q};
      `checkh(r.size(), s1 ? 1 : 2);
      `checkh(r[0], s1 ? 8 : 7);
      r = {s1 ? q : (s2 ? '{default: one} : '{0: one, default: 1'b0})};
      `checkh(r.size(), s1 ? 2 : 1);
      `checkh(r[0], s1 ? 7 : s2 ? 31'h7fffffff : 1);
      r = {s1 ? (s2 ? q : '{1: one, default: 1'b0}) : q};
      `checkh(r.size(), (s1 && !s2) ? 1 : 2);
      `checkh(r[0], (s1 && !s2) ? 2 : 7);
      b = '{1'b0};
      rb = {s1 ? b : '{default: s2 ? one : 1'b0}};
      `checkh(rb.size(), 1);
      `checkh(rb[0], s1 ? 1'b0 : s2);
      d = '{3, 4};
      rd = {s1 ? d : '{default: one}};
      `checkh(rd.size(), s1 ? 2 : 1);
      `checkh(rd[0], s1 ? 3 : 32'hffffffff);
      iq = '{5};
      f = {s1 ? iq : '{2: one, default: 1'b0}, 6};
      `checkh(f[0], s1 ? 5 : 4);
      `checkh(f[1], 6);
      // Beside an array of equivalent elements, also a bounded queue
      bq = '{9};
      ri = {s1 ? bq : '{1: one, default: 1'b0}};
      `checkh(ri.size(), 1);
      `checkh(ri[0], s1 ? 9 : 2);
      sv = '{8'h11};
      rp = {s1 ? sv : '{f: 8'h80}};
      `checkh(rp.size(), 1);
      `checkh(rp[0].f, s1 ? 8'h11 : 8'h80);
      // Beside an array of other elements where the condition is known not to select it
      // verilator lint_off WIDTHEXPAND
      ri = {1'b1 ? sq2 : '{default: one}};
      `checkh(ri.size(), 2);
      `checkh(ri[0], 32'hfffffffd);
      ri = {P1 ? sq2 : (s1 ? '{default: one} : 5)};
      `checkh(ri.size(), 2);
      `checkh(ri[1], 4);
      // verilator lint_off WIDTHTRUNC
      ri = {s1 ? sq2 : (1'b0 ? '{default: one} : 5)};
      // verilator lint_on WIDTHTRUNC
      `checkh(ri.size(), s1 ? 2 : 1);
      `checkh(ri[0], s1 ? 32'hfffffffd : 5);
      // verilator lint_on WIDTHEXPAND
      // In a conditional operand of the item, as its type
      ny = 2'b10;
      // verilator lint_off WIDTHEXPAND
      rn = {1'b0 ? qn : (s1 ? '{default: one} : ny)};
      // verilator lint_on WIDTHEXPAND
      `checkh(rn.size(), 1);
      `checkh(rn[0], s1 ? 8'hff : 8'h2);
      // Beside an element that is an array, an array of the elements
      row = '{3};
      rows = {s1 ? row : '{1, 2}};
      `checkh(rows.size(), 1);
      `checkh(rows[0].size(), s1 ? 1 : 2);
    end
    // Keyed assignment patterns without a type, accepted the same way
    begin
      aq_int_t r;
      aq_int_t rs;
      int ti;
      r = {'{default: 1'b1}};
      ti = '{default: 1'b1};
      rs = {ti};
      `checkh(r.size(), 1);
      `checkh(r[0], rs[0]);
      `checkh(r[0], 'hffffffff);
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{0: 1'b1, 1: 1'b1}, 3};
      rs = {aq_int_t'{0: 1'b1, 1: 1'b1}, 3};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), 3);
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h1);
      `checkh(r[2], 'h3);
    end
    begin
      aq_struct_t r;
      r = {'{a: 1, b: 2}};
      `checkh(r.size(), 1);
      `checkh(r[0].a, 1);
      `checkh(r[0].b, 2);
      r = {'{default: 3}};
      `checkh(r[0].a, 3);
      `checkh(r[0].b, 3);
      r = {'{int: 5}};
      `checkh(r[0].a, 5);
      `checkh(r[0].b, 5);
    end
    begin
      aq_packed_t r;
      aq_packed_t rs;
      r = {'{default: 8'h1}};
      `checkh(r.size(), 1);
      `checkh(r[0], 'h101);
      r = {'{0: 8'h1, 1: 8'h2}};
      `checkh(r[0], 'h201);
      // Each pattern member is extended to the element, also as upstream warns
      // verilator lint_off WIDTHEXPAND
      r = {'{0: 8'h1, 1: 8'h2}, 16'h0304};
      rs = {aq_packed_t'{0: 8'h1, 1: 8'h2}, 16'h0304};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), 3);
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r[0], 'h1);
      `checkh(r[1], 'h2);
      `checkh(r[2], 'h304);
    end
    begin
      aq_packedstruct_t r;
      r = {'{a: 8'h1, b: 8'h2}};
      `checkh(r.size(), 1);
      `checkh(r[0], 'h102);
      r = {'{default: 8'h1}};
      `checkh(r[0], 'h101);
    end
    begin
      aq_qq_t r;
      r = {'{0: 4, 1: 5}};
      `checkh(r.size(), 1);
      `checkh(r[0].size(), 2);
      `checkh(r[0][1], 5);
      r = {'{0: 4, 1: 5}, iq_t'{6}};
      `checkh(r.size(), 2);
      `checkh(r[0].size(), 2);
      `checkh(r[0][0], 4);
      `checkh(r[0][1], 5);
      `checkh(r[1][0], 6);
    end
    begin
      aq_fixedelem_t r;
      r = {'{default: 4}};
      `checkh(r.size(), 1);
      `checkh(r[0][0], 4);
      `checkh(r[0][1], 4);
      r = {'{0: 4, 1: 5}};
      `checkh(r[0][0], 4);
      `checkh(r[0][1], 5);
    end
    begin
      aq_dynelem_t r;
      r = {'{0: 4, 1: 5}};
      `checkh(r.size(), 1);
      `checkh(r[0].size(), 2);
      `checkh(r[0][1], 5);
    end
    // A context-determined operand, as in the typed equivalent, or a variable of the array type
    begin
      logic [7:0] c8;
      aq_int_t r;
      aq_int_t rs;
      int tv[$];
      c8 = 8'h01;
      // Each pattern member is extended to the element, as warned
      // verilator lint_off WIDTHEXPAND
      r = {'{~c8, 5}, 3};
      rs = {aq_int_t'{~c8, 5}, 3};
      tv = '{~c8, 5};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), 3);
      foreach (rs[i]) `checkh(r[i], rs[i]);
      rs = {tv, 3};
      foreach (rs[i]) `checkh(r[i], rs[i]);
      `checkh(r[0], 'hfffffffe);
    end
    // The only item, of int, beside braces, which are a vector concatenation there
    for (int k = 0; k < 2; ++k) begin
      bit sel;
      aq_int_t r;
      sel = k[0];
      r = {sel ? '{default: 1'b1} : {16'h1234, 16'h5678}};
      `checkh(r.size(), 1);
      `checkh(r[0], sel ? 32'hffffffff : 32'h12345678);
    end
    begin  // typed patterns of an integral type, each one element
      typedef int w_t;
      typedef logic [3:0] n_t;
      w_t r[$];
      n_t rn[$];
      int ri[$];
      bit v;
      v = 1'b1;
      r = {w_t'{default: v}};
      `checkh(r.size(), 1);
      `checkh(r[0], 32'hffffffff);
      r = {w_t'{default: v}, 5};
      `checkh(r.size(), 2);
      `checkh(r[0], 32'hffffffff);
      `checkh(r[1], 5);
      rn = {n_t'{v, 1'b0, v, 1'b0}};
      `checkh(rn.size(), 1);
      `checkh(rn[0], 4'ha);
      rn = {n_t'{default: v}, 4'h3};
      `checkh(rn.size(), 2);
      `checkh(rn[0], 4'hf);
      `checkh(rn[1], 4'h3);
      ri = {int'{default: v}};
      `checkh(ri.size(), 1);
      `checkh(ri[0], 32'hffffffff);
    end
    begin  // typed patterns of a packed structure, each one element
      aq_packedstruct_t r;
      logic [7:0] b5;
      b5 = 8'h5;
      r = {ps_t'{default: b5}};
      `checkh(r.size(), 1);
      `checkh(r[0], 16'h0505);
      r = {ps_t'{8'h1, 8'h2}};
      `checkh(r.size(), 1);
      `checkh(r[0], 16'h0102);
      r = {ps_t'{default: b5}, 16'h0304};
      `checkh(r.size(), 2);
      `checkh(r[0], 16'h0505);
      `checkh(r[1], 16'h0304);
      r = {ps_t'{8'h1, 8'h2}, 16'h0304};
      `checkh(r.size(), 2);
      `checkh(r[0], 16'h0102);
    end
    // For a fixed-size target, a pattern without a type takes the element type
    begin
      s_t sf2[2];
      sf2 = {'{1, 2}, '{3, 4}};
      `checkh(sf2[0].a, 1);
      `checkh(sf2[0].b, 2);
      `checkh(sf2[1].a, 3);
      `checkh(sf2[1].b, 4);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
