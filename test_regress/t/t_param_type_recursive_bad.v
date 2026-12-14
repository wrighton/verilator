// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface Sink #(
    type T = int
);
  T v;
endinterface

typedef a_t;
typedef a_t b_t;
typedef b_t a_t;
typedef struct {
  a_t m;
  int n;
} s_t;
typedef a_t q_t[$];
typedef int aa_t[a_t];
typedef a_t cd_t[];
typedef a_t ua_t[3];
typedef a_t [1:0] pa_t;
typedef union {
  a_t m;
  int n;
} un_t;
typedef struct packed {a_t [1:0] m;} ps_t;
typedef struct c_t;
typedef struct {c_t c;} c_t;
typedef struct e_t;
typedef struct {e_t q[$];} e_t;
typedef struct f_t;
typedef struct packed {
  logic a;
  f_t [1:0] f;
} f_t;
typedef struct u_t;
typedef struct {u_t u[2];} u_t;
typedef struct d_t;
typedef struct {d_t d[];} d_t;
typedef struct v_t;
typedef struct {v_t v[int];} v_t;
typedef struct k_t;
typedef struct {int k[k_t];} k_t;
typedef struct w_t;
typedef struct {w_t w[*];} w_t;

// A type parameter default through a circular typedef, given to another
module D_s_t #(
    type P = s_t
);
  Sink #(.T(P)) snk ();
endmodule

// A type parameter default through a circular typedef, given to another
module D_q_t #(
    type P = q_t
);
  Sink #(.T(P)) snk ();
endmodule

// A type parameter default through a circular typedef, given to another
module D_aa_t #(
    type P = aa_t
);
  Sink #(.T(P)) snk ();
endmodule

// A type parameter default through a circular typedef, given to another
module D_cd_t #(
    type P = cd_t
);
  Sink #(.T(P)) snk ();
endmodule

// A type parameter default through a circular typedef, given to another
module D_ua_t #(
    type P = ua_t
);
  Sink #(.T(P)) snk ();
endmodule

// A type parameter default through a circular typedef, given to another
module D_pa_t #(
    type P = pa_t
);
  Sink #(.T(P)) snk ();
endmodule

// A type parameter default through a circular typedef, given to another
module D_un_t #(
    type P = un_t
);
  Sink #(.T(P)) snk ();
endmodule

// A type parameter default through a circular typedef, given to another
module D_ps_t #(
    type P = ps_t
);
  Sink #(.T(P)) snk ();
endmodule

// Value parameters of a type through a circular typedef
module V_ua #(
    parameter ua_t P = '{0, 0, 0}
);
endmodule

module V_ps #(
    parameter ps_t P = 0
);
endmodule

module t;
  Sink #(.T(s_t)) snk_s ();
  Sink #(.T(q_t)) snk_q ();
  Sink #(.T(aa_t)) snk_aa ();
  Sink #(.T(c_t)) snk_c ();
  Sink #(.T(e_t)) snk_e ();
  Sink #(.T(f_t)) snk_f ();
  Sink #(.T(u_t)) snk_u ();
  Sink #(.T(d_t)) snk_d ();
  Sink #(.T(v_t)) snk_v ();
  Sink #(.T(k_t)) snk_k ();
  Sink #(.T(w_t)) snk_w ();
  Sink #(.T(cd_t)) snk_cd ();
  Sink #(.T(ua_t)) snk_ua ();
  Sink #(.T(pa_t)) snk_pa ();
  Sink #(.T(un_t)) snk_un ();
  Sink #(.T(ps_t)) snk_ps ();
  localparam type L_s = s_t;
  Sink #(.T(L_s)) lp_s ();
  localparam type L_q = q_t;
  Sink #(.T(L_q)) lp_q ();
  localparam type L_aa = aa_t;
  Sink #(.T(L_aa)) lp_aa ();
  localparam type L_cd = cd_t;
  Sink #(.T(L_cd)) lp_cd ();
  localparam type L_ua = ua_t;
  Sink #(.T(L_ua)) lp_ua ();
  localparam type L_pa = pa_t;
  Sink #(.T(L_pa)) lp_pa ();
  localparam type L_un = un_t;
  Sink #(.T(L_un)) lp_un ();
  localparam type L_ps = ps_t;
  Sink #(.T(L_ps)) lp_ps ();
  s_t v_s;
  Sink #(.T(type (v_s))) tv_s ();
  q_t v_q;
  Sink #(.T(type (v_q))) tv_q ();
  aa_t v_aa;
  Sink #(.T(type (v_aa))) tv_aa ();
  cd_t v_cd;
  Sink #(.T(type (v_cd))) tv_cd ();
  ua_t v_ua;
  Sink #(.T(type (v_ua))) tv_ua ();
  pa_t v_pa;
  Sink #(.T(type (v_pa))) tv_pa ();
  un_t v_un;
  Sink #(.T(type (v_un))) tv_un ();
  ps_t v_ps;
  Sink #(.T(type (v_ps))) tv_ps ();
  D_s_t def_s ();
  D_q_t def_q ();
  D_aa_t def_aa ();
  D_cd_t def_cd ();
  D_ua_t def_ua ();
  D_pa_t def_pa ();
  D_un_t def_un ();
  D_ps_t def_ps ();
  V_ua #(.P('{0, 0, 0})) vo_ua ();
  V_ua vd_ua ();
  localparam ua_t VL_ua = '{0, 0, 0};
  V_ps #(.P(0)) vo_ps ();
  V_ps vd_ps ();
  localparam ps_t VL_ps = 0;
endmodule
