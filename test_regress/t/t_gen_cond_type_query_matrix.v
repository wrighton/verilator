// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Type queries in generate conditions through an instance below another module, so read
// before it is specialized: what the queried declaration's width depends on (a value or type
// parameter of the module, a package parameter or type, a class parameter, a localparam,
// nothing, or the interface) x how it is declared (directly, through a typedef, through a
// function) x what the instance or its interface overrides (nothing, a value or type parameter,
// an unrelated one, the interface)
// The rows read correctly

package mx_pkg;
  localparam int W = 6;
  typedef logic [W-1:0] w_t;
endpackage
class mx_cls;
  localparam int W = 7;
endclass
interface mbus #(
    parameter int W = 4
) ();
  typedef logic [W-1:0] word_t;
  logic [W-1:0] d;
endinterface
module kq_mparam_direct_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [P-1:0] v;
endmodule
module mid_mparam_direct_none;
  mbus mb ();
  kq_mparam_direct_none k (.b(mb));
endmodule
module kq_mparam_direct_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [P-1:0] v;
endmodule
module mid_mparam_direct_type;
  mbus mb ();
  kq_mparam_direct_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_mparam_direct_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [P-1:0] v;
endmodule
module mid_mparam_direct_unrelated;
  mbus mb ();
  kq_mparam_direct_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_mparam_direct_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [P-1:0] v;
endmodule
module mid_mparam_direct_iface;
  mbus #(.W(5)) mb ();
  kq_mparam_direct_iface k (.b(mb));
endmodule
module kq_mparam_typedef_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  typedef logic [P-1:0] t_t;
  t_t v;
endmodule
module mid_mparam_typedef_none;
  mbus mb ();
  kq_mparam_typedef_none k (.b(mb));
endmodule
module kq_mparam_function_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return P;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_mparam_function_none;
  mbus mb ();
  kq_mparam_function_none k (.b(mb));
endmodule
module kq_mparam_function_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return P;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_mparam_function_type;
  mbus mb ();
  kq_mparam_function_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_mparam_function_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return P;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_mparam_function_unrelated;
  mbus mb ();
  kq_mparam_function_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_mparam_function_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return P;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_mparam_function_iface;
  mbus #(.W(5)) mb ();
  kq_mparam_function_iface k (.b(mb));
endmodule
module kq_tparam_direct_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  T v;
endmodule
module mid_tparam_direct_none;
  mbus mb ();
  kq_tparam_direct_none k (.b(mb));
endmodule
module kq_tparam_typedef_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  typedef T t_t;
  t_t v;
endmodule
module mid_tparam_typedef_none;
  mbus mb ();
  kq_tparam_typedef_none k (.b(mb));
endmodule
module kq_tparam_function_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(T);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_tparam_function_none;
  mbus mb ();
  kq_tparam_function_none k (.b(mb));
endmodule
module kq_tparam_function_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(T);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_tparam_function_value;
  mbus mb ();
  kq_tparam_function_value #(.P(12)) k (.b(mb));
endmodule
module kq_tparam_function_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(T);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_tparam_function_unrelated;
  mbus mb ();
  kq_tparam_function_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_tparam_function_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(T);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_tparam_function_iface;
  mbus #(.W(5)) mb ();
  kq_tparam_function_iface k (.b(mb));
endmodule
module kq_pkg_direct_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_pkg::W-1:0] v;
endmodule
module mid_pkg_direct_none;
  mbus mb ();
  kq_pkg_direct_none k (.b(mb));
endmodule
module kq_pkg_direct_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_pkg::W-1:0] v;
endmodule
module mid_pkg_direct_value;
  mbus mb ();
  kq_pkg_direct_value #(.P(12)) k (.b(mb));
endmodule
module kq_pkg_direct_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_pkg::W-1:0] v;
endmodule
module mid_pkg_direct_type;
  mbus mb ();
  kq_pkg_direct_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_pkg_direct_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_pkg::W-1:0] v;
endmodule
module mid_pkg_direct_unrelated;
  mbus mb ();
  kq_pkg_direct_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_pkg_direct_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_pkg::W-1:0] v;
endmodule
module mid_pkg_direct_iface;
  mbus #(.W(5)) mb ();
  kq_pkg_direct_iface k (.b(mb));
endmodule
module kq_pkg_typedef_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  typedef logic [mx_pkg::W-1:0] t_t;
  t_t v;
endmodule
module mid_pkg_typedef_none;
  mbus mb ();
  kq_pkg_typedef_none k (.b(mb));
endmodule
module kq_pkg_function_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_pkg::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkg_function_none;
  mbus mb ();
  kq_pkg_function_none k (.b(mb));
endmodule
module kq_pkg_function_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_pkg::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkg_function_value;
  mbus mb ();
  kq_pkg_function_value #(.P(12)) k (.b(mb));
endmodule
module kq_pkg_function_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_pkg::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkg_function_type;
  mbus mb ();
  kq_pkg_function_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_pkg_function_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_pkg::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkg_function_unrelated;
  mbus mb ();
  kq_pkg_function_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_pkg_function_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_pkg::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkg_function_iface;
  mbus #(.W(5)) mb ();
  kq_pkg_function_iface k (.b(mb));
endmodule
module kq_local_direct_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [L-1:0] v;
endmodule
module mid_local_direct_none;
  mbus mb ();
  kq_local_direct_none k (.b(mb));
endmodule
module kq_local_direct_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [L-1:0] v;
endmodule
module mid_local_direct_type;
  mbus mb ();
  kq_local_direct_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_local_direct_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [L-1:0] v;
endmodule
module mid_local_direct_unrelated;
  mbus mb ();
  kq_local_direct_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_local_direct_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [L-1:0] v;
endmodule
module mid_local_direct_iface;
  mbus #(.W(5)) mb ();
  kq_local_direct_iface k (.b(mb));
endmodule
module kq_local_typedef_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  typedef logic [L-1:0] t_t;
  t_t v;
endmodule
module mid_local_typedef_none;
  mbus mb ();
  kq_local_typedef_none k (.b(mb));
endmodule
module kq_local_function_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return L;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_local_function_none;
  mbus mb ();
  kq_local_function_none k (.b(mb));
endmodule
module kq_local_function_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return L;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_local_function_type;
  mbus mb ();
  kq_local_function_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_local_function_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return L;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_local_function_unrelated;
  mbus mb ();
  kq_local_function_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_local_function_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return L;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_local_function_iface;
  mbus #(.W(5)) mb ();
  kq_local_function_iface k (.b(mb));
endmodule
module kq_fixed_direct_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [5-1:0] v;
endmodule
module mid_fixed_direct_none;
  mbus mb ();
  kq_fixed_direct_none k (.b(mb));
endmodule
module kq_fixed_direct_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [5-1:0] v;
endmodule
module mid_fixed_direct_value;
  mbus mb ();
  kq_fixed_direct_value #(.P(12)) k (.b(mb));
endmodule
module kq_fixed_direct_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [5-1:0] v;
endmodule
module mid_fixed_direct_type;
  mbus mb ();
  kq_fixed_direct_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_fixed_direct_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [5-1:0] v;
endmodule
module mid_fixed_direct_unrelated;
  mbus mb ();
  kq_fixed_direct_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_fixed_direct_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [5-1:0] v;
endmodule
module mid_fixed_direct_iface;
  mbus #(.W(5)) mb ();
  kq_fixed_direct_iface k (.b(mb));
endmodule
module kq_fixed_typedef_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  typedef logic [5-1:0] t_t;
  t_t v;
endmodule
module mid_fixed_typedef_none;
  mbus mb ();
  kq_fixed_typedef_none k (.b(mb));
endmodule
module kq_fixed_function_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return 5;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_fixed_function_none;
  mbus mb ();
  kq_fixed_function_none k (.b(mb));
endmodule
module kq_fixed_function_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return 5;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_fixed_function_value;
  mbus mb ();
  kq_fixed_function_value #(.P(12)) k (.b(mb));
endmodule
module kq_fixed_function_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return 5;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_fixed_function_type;
  mbus mb ();
  kq_fixed_function_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_fixed_function_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return 5;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_fixed_function_unrelated;
  mbus mb ();
  kq_fixed_function_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_fixed_function_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return 5;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_fixed_function_iface;
  mbus #(.W(5)) mb ();
  kq_fixed_function_iface k (.b(mb));
endmodule
module kq_iface_direct_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [$bits(b.d)-1:0] v;
endmodule
module mid_iface_direct_none;
  mbus mb ();
  kq_iface_direct_none k (.b(mb));
endmodule
module kq_iface_direct_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [$bits(b.d)-1:0] v;
endmodule
module mid_iface_direct_value;
  mbus mb ();
  kq_iface_direct_value #(.P(12)) k (.b(mb));
endmodule
module kq_iface_direct_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [$bits(b.d)-1:0] v;
endmodule
module mid_iface_direct_type;
  mbus mb ();
  kq_iface_direct_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_iface_direct_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [$bits(b.d)-1:0] v;
endmodule
module mid_iface_direct_unrelated;
  mbus mb ();
  kq_iface_direct_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_iface_typedef_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  typedef b.word_t t_t;
  t_t v;
endmodule
module mid_iface_typedef_none;
  mbus mb ();
  kq_iface_typedef_none k (.b(mb));
endmodule
module kq_iface_function_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(b.d);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_iface_function_none;
  mbus mb ();
  kq_iface_function_none k (.b(mb));
endmodule
module kq_iface_function_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(b.d);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_iface_function_value;
  mbus mb ();
  kq_iface_function_value #(.P(12)) k (.b(mb));
endmodule
module kq_iface_function_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(b.d);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_iface_function_type;
  mbus mb ();
  kq_iface_function_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_iface_function_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(b.d);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_iface_function_unrelated;
  mbus mb ();
  kq_iface_function_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_pkgtype_direct_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  mx_pkg::w_t v;
endmodule
module mid_pkgtype_direct_none;
  mbus mb ();
  kq_pkgtype_direct_none k (.b(mb));
endmodule
module kq_pkgtype_direct_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  mx_pkg::w_t v;
endmodule
module mid_pkgtype_direct_value;
  mbus mb ();
  kq_pkgtype_direct_value #(.P(12)) k (.b(mb));
endmodule
module kq_pkgtype_direct_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  mx_pkg::w_t v;
endmodule
module mid_pkgtype_direct_type;
  mbus mb ();
  kq_pkgtype_direct_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_pkgtype_direct_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  mx_pkg::w_t v;
endmodule
module mid_pkgtype_direct_unrelated;
  mbus mb ();
  kq_pkgtype_direct_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_pkgtype_direct_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  mx_pkg::w_t v;
endmodule
module mid_pkgtype_direct_iface;
  mbus #(.W(5)) mb ();
  kq_pkgtype_direct_iface k (.b(mb));
endmodule
module kq_pkgtype_typedef_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  typedef mx_pkg::w_t t_t;
  t_t v;
endmodule
module mid_pkgtype_typedef_none;
  mbus mb ();
  kq_pkgtype_typedef_none k (.b(mb));
endmodule
module kq_pkgtype_function_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(mx_pkg::w_t);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkgtype_function_none;
  mbus mb ();
  kq_pkgtype_function_none k (.b(mb));
endmodule
module kq_pkgtype_function_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(mx_pkg::w_t);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkgtype_function_value;
  mbus mb ();
  kq_pkgtype_function_value #(.P(12)) k (.b(mb));
endmodule
module kq_pkgtype_function_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(mx_pkg::w_t);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkgtype_function_type;
  mbus mb ();
  kq_pkgtype_function_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_pkgtype_function_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(mx_pkg::w_t);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkgtype_function_unrelated;
  mbus mb ();
  kq_pkgtype_function_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_pkgtype_function_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return $bits(mx_pkg::w_t);
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_pkgtype_function_iface;
  mbus #(.W(5)) mb ();
  kq_pkgtype_function_iface k (.b(mb));
endmodule
module kq_class_direct_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_cls::W-1:0] v;
endmodule
module mid_class_direct_none;
  mbus mb ();
  kq_class_direct_none k (.b(mb));
endmodule
module kq_class_direct_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_cls::W-1:0] v;
endmodule
module mid_class_direct_value;
  mbus mb ();
  kq_class_direct_value #(.P(12)) k (.b(mb));
endmodule
module kq_class_direct_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_cls::W-1:0] v;
endmodule
module mid_class_direct_type;
  mbus mb ();
  kq_class_direct_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_class_direct_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_cls::W-1:0] v;
endmodule
module mid_class_direct_unrelated;
  mbus mb ();
  kq_class_direct_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_class_direct_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [mx_cls::W-1:0] v;
endmodule
module mid_class_direct_iface;
  mbus #(.W(5)) mb ();
  kq_class_direct_iface k (.b(mb));
endmodule
module kq_class_typedef_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  typedef logic [mx_cls::W-1:0] t_t;
  t_t v;
endmodule
module mid_class_typedef_none;
  mbus mb ();
  kq_class_typedef_none k (.b(mb));
endmodule
module kq_class_function_none #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_cls::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_class_function_none;
  mbus mb ();
  kq_class_function_none k (.b(mb));
endmodule
module kq_class_function_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_cls::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_class_function_value;
  mbus mb ();
  kq_class_function_value #(.P(12)) k (.b(mb));
endmodule
module kq_class_function_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_cls::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_class_function_type;
  mbus mb ();
  kq_class_function_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_class_function_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_cls::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_class_function_unrelated;
  mbus mb ();
  kq_class_function_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_class_function_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  function automatic int fw();
    return mx_cls::W;
  endfunction
  logic [fw()-1:0] v;
endmodule
module mid_class_function_iface;
  mbus #(.W(5)) mb ();
  kq_class_function_iface k (.b(mb));
endmodule

module t;

  mid_mparam_direct_none m_mparam_direct_none ();
  if ($bits(m_mparam_direct_none.k.v) == 9) begin : g_mparam_direct_none
  end else begin : g_mparam_direct_none
    $error("Wrong branch");
  end

  mid_mparam_direct_type m_mparam_direct_type ();
  if ($bits(m_mparam_direct_type.k.v) == 9) begin : g_mparam_direct_type
  end else begin : g_mparam_direct_type
    $error("Wrong branch");
  end

  mid_mparam_direct_unrelated m_mparam_direct_unrelated ();
  if ($bits(m_mparam_direct_unrelated.k.v) == 9) begin : g_mparam_direct_unrelated
  end else begin : g_mparam_direct_unrelated
    $error("Wrong branch");
  end

  mid_mparam_direct_iface m_mparam_direct_iface ();
  if ($bits(m_mparam_direct_iface.k.v) == 9) begin : g_mparam_direct_iface
  end else begin : g_mparam_direct_iface
    $error("Wrong branch");
  end

  mid_mparam_typedef_none m_mparam_typedef_none ();
  if ($bits(m_mparam_typedef_none.k.v) == 9) begin : g_mparam_typedef_none
  end else begin : g_mparam_typedef_none
    $error("Wrong branch");
  end

  mid_mparam_function_none m_mparam_function_none ();
  if ($bits(m_mparam_function_none.k.v) == 9) begin : g_mparam_function_none
  end else begin : g_mparam_function_none
    $error("Wrong branch");
  end

  mid_mparam_function_type m_mparam_function_type ();
  if ($bits(m_mparam_function_type.k.v) == 9) begin : g_mparam_function_type
  end else begin : g_mparam_function_type
    $error("Wrong branch");
  end

  mid_mparam_function_unrelated m_mparam_function_unrelated ();
  if ($bits(m_mparam_function_unrelated.k.v) == 9) begin : g_mparam_function_unrelated
  end else begin : g_mparam_function_unrelated
    $error("Wrong branch");
  end

  mid_mparam_function_iface m_mparam_function_iface ();
  if ($bits(m_mparam_function_iface.k.v) == 9) begin : g_mparam_function_iface
  end else begin : g_mparam_function_iface
    $error("Wrong branch");
  end

  mid_tparam_direct_none m_tparam_direct_none ();
  if ($bits(m_tparam_direct_none.k.v) == 2) begin : g_tparam_direct_none
  end else begin : g_tparam_direct_none
    $error("Wrong branch");
  end

  mid_tparam_typedef_none m_tparam_typedef_none ();
  if ($bits(m_tparam_typedef_none.k.v) == 2) begin : g_tparam_typedef_none
  end else begin : g_tparam_typedef_none
    $error("Wrong branch");
  end

  mid_tparam_function_none m_tparam_function_none ();
  if ($bits(m_tparam_function_none.k.v) == 2) begin : g_tparam_function_none
  end else begin : g_tparam_function_none
    $error("Wrong branch");
  end

  mid_tparam_function_value m_tparam_function_value ();
  if ($bits(m_tparam_function_value.k.v) == 2) begin : g_tparam_function_value
  end else begin : g_tparam_function_value
    $error("Wrong branch");
  end

  mid_tparam_function_unrelated m_tparam_function_unrelated ();
  if ($bits(m_tparam_function_unrelated.k.v) == 2) begin : g_tparam_function_unrelated
  end else begin : g_tparam_function_unrelated
    $error("Wrong branch");
  end

  mid_tparam_function_iface m_tparam_function_iface ();
  if ($bits(m_tparam_function_iface.k.v) == 2) begin : g_tparam_function_iface
  end else begin : g_tparam_function_iface
    $error("Wrong branch");
  end

  mid_pkg_direct_none m_pkg_direct_none ();
  if ($bits(m_pkg_direct_none.k.v) == 6) begin : g_pkg_direct_none
  end else begin : g_pkg_direct_none
    $error("Wrong branch");
  end

  mid_pkg_direct_value m_pkg_direct_value ();
  if ($bits(m_pkg_direct_value.k.v) == 6) begin : g_pkg_direct_value
  end else begin : g_pkg_direct_value
    $error("Wrong branch");
  end

  mid_pkg_direct_type m_pkg_direct_type ();
  if ($bits(m_pkg_direct_type.k.v) == 6) begin : g_pkg_direct_type
  end else begin : g_pkg_direct_type
    $error("Wrong branch");
  end

  mid_pkg_direct_unrelated m_pkg_direct_unrelated ();
  if ($bits(m_pkg_direct_unrelated.k.v) == 6) begin : g_pkg_direct_unrelated
  end else begin : g_pkg_direct_unrelated
    $error("Wrong branch");
  end

  mid_pkg_direct_iface m_pkg_direct_iface ();
  if ($bits(m_pkg_direct_iface.k.v) == 6) begin : g_pkg_direct_iface
  end else begin : g_pkg_direct_iface
    $error("Wrong branch");
  end

  mid_pkg_typedef_none m_pkg_typedef_none ();
  if ($bits(m_pkg_typedef_none.k.v) == 6) begin : g_pkg_typedef_none
  end else begin : g_pkg_typedef_none
    $error("Wrong branch");
  end

  mid_pkg_function_none m_pkg_function_none ();
  if ($bits(m_pkg_function_none.k.v) == 6) begin : g_pkg_function_none
  end else begin : g_pkg_function_none
    $error("Wrong branch");
  end

  mid_pkg_function_value m_pkg_function_value ();
  if ($bits(m_pkg_function_value.k.v) == 6) begin : g_pkg_function_value
  end else begin : g_pkg_function_value
    $error("Wrong branch");
  end

  mid_pkg_function_type m_pkg_function_type ();
  if ($bits(m_pkg_function_type.k.v) == 6) begin : g_pkg_function_type
  end else begin : g_pkg_function_type
    $error("Wrong branch");
  end

  mid_pkg_function_unrelated m_pkg_function_unrelated ();
  if ($bits(m_pkg_function_unrelated.k.v) == 6) begin : g_pkg_function_unrelated
  end else begin : g_pkg_function_unrelated
    $error("Wrong branch");
  end

  mid_pkg_function_iface m_pkg_function_iface ();
  if ($bits(m_pkg_function_iface.k.v) == 6) begin : g_pkg_function_iface
  end else begin : g_pkg_function_iface
    $error("Wrong branch");
  end

  mid_local_direct_none m_local_direct_none ();
  if ($bits(m_local_direct_none.k.v) == 10) begin : g_local_direct_none
  end else begin : g_local_direct_none
    $error("Wrong branch");
  end

  mid_local_direct_type m_local_direct_type ();
  if ($bits(m_local_direct_type.k.v) == 10) begin : g_local_direct_type
  end else begin : g_local_direct_type
    $error("Wrong branch");
  end

  mid_local_direct_unrelated m_local_direct_unrelated ();
  if ($bits(m_local_direct_unrelated.k.v) == 10) begin : g_local_direct_unrelated
  end else begin : g_local_direct_unrelated
    $error("Wrong branch");
  end

  mid_local_direct_iface m_local_direct_iface ();
  if ($bits(m_local_direct_iface.k.v) == 10) begin : g_local_direct_iface
  end else begin : g_local_direct_iface
    $error("Wrong branch");
  end

  mid_local_typedef_none m_local_typedef_none ();
  if ($bits(m_local_typedef_none.k.v) == 10) begin : g_local_typedef_none
  end else begin : g_local_typedef_none
    $error("Wrong branch");
  end

  mid_local_function_none m_local_function_none ();
  if ($bits(m_local_function_none.k.v) == 10) begin : g_local_function_none
  end else begin : g_local_function_none
    $error("Wrong branch");
  end

  mid_local_function_type m_local_function_type ();
  if ($bits(m_local_function_type.k.v) == 10) begin : g_local_function_type
  end else begin : g_local_function_type
    $error("Wrong branch");
  end

  mid_local_function_unrelated m_local_function_unrelated ();
  if ($bits(m_local_function_unrelated.k.v) == 10) begin : g_local_function_unrelated
  end else begin : g_local_function_unrelated
    $error("Wrong branch");
  end

  mid_local_function_iface m_local_function_iface ();
  if ($bits(m_local_function_iface.k.v) == 10) begin : g_local_function_iface
  end else begin : g_local_function_iface
    $error("Wrong branch");
  end

  mid_fixed_direct_none m_fixed_direct_none ();
  if ($bits(m_fixed_direct_none.k.v) == 5) begin : g_fixed_direct_none
  end else begin : g_fixed_direct_none
    $error("Wrong branch");
  end

  mid_fixed_direct_value m_fixed_direct_value ();
  if ($bits(m_fixed_direct_value.k.v) == 5) begin : g_fixed_direct_value
  end else begin : g_fixed_direct_value
    $error("Wrong branch");
  end

  mid_fixed_direct_type m_fixed_direct_type ();
  if ($bits(m_fixed_direct_type.k.v) == 5) begin : g_fixed_direct_type
  end else begin : g_fixed_direct_type
    $error("Wrong branch");
  end

  mid_fixed_direct_unrelated m_fixed_direct_unrelated ();
  if ($bits(m_fixed_direct_unrelated.k.v) == 5) begin : g_fixed_direct_unrelated
  end else begin : g_fixed_direct_unrelated
    $error("Wrong branch");
  end

  mid_fixed_direct_iface m_fixed_direct_iface ();
  if ($bits(m_fixed_direct_iface.k.v) == 5) begin : g_fixed_direct_iface
  end else begin : g_fixed_direct_iface
    $error("Wrong branch");
  end

  mid_fixed_typedef_none m_fixed_typedef_none ();
  if ($bits(m_fixed_typedef_none.k.v) == 5) begin : g_fixed_typedef_none
  end else begin : g_fixed_typedef_none
    $error("Wrong branch");
  end

  mid_fixed_function_none m_fixed_function_none ();
  if ($bits(m_fixed_function_none.k.v) == 5) begin : g_fixed_function_none
  end else begin : g_fixed_function_none
    $error("Wrong branch");
  end

  mid_fixed_function_value m_fixed_function_value ();
  if ($bits(m_fixed_function_value.k.v) == 5) begin : g_fixed_function_value
  end else begin : g_fixed_function_value
    $error("Wrong branch");
  end

  mid_fixed_function_type m_fixed_function_type ();
  if ($bits(m_fixed_function_type.k.v) == 5) begin : g_fixed_function_type
  end else begin : g_fixed_function_type
    $error("Wrong branch");
  end

  mid_fixed_function_unrelated m_fixed_function_unrelated ();
  if ($bits(m_fixed_function_unrelated.k.v) == 5) begin : g_fixed_function_unrelated
  end else begin : g_fixed_function_unrelated
    $error("Wrong branch");
  end

  mid_fixed_function_iface m_fixed_function_iface ();
  if ($bits(m_fixed_function_iface.k.v) == 5) begin : g_fixed_function_iface
  end else begin : g_fixed_function_iface
    $error("Wrong branch");
  end

  mid_iface_direct_none m_iface_direct_none ();
  if ($bits(m_iface_direct_none.k.v) == 4) begin : g_iface_direct_none
  end else begin : g_iface_direct_none
    $error("Wrong branch");
  end

  mid_iface_direct_value m_iface_direct_value ();
  if ($bits(m_iface_direct_value.k.v) == 4) begin : g_iface_direct_value
  end else begin : g_iface_direct_value
    $error("Wrong branch");
  end

  mid_iface_direct_type m_iface_direct_type ();
  if ($bits(m_iface_direct_type.k.v) == 4) begin : g_iface_direct_type
  end else begin : g_iface_direct_type
    $error("Wrong branch");
  end

  mid_iface_direct_unrelated m_iface_direct_unrelated ();
  if ($bits(m_iface_direct_unrelated.k.v) == 4) begin : g_iface_direct_unrelated
  end else begin : g_iface_direct_unrelated
    $error("Wrong branch");
  end

  mid_iface_typedef_none m_iface_typedef_none ();
  if ($bits(m_iface_typedef_none.k.v) == 4) begin : g_iface_typedef_none
  end else begin : g_iface_typedef_none
    $error("Wrong branch");
  end

  mid_iface_function_none m_iface_function_none ();
  if ($bits(m_iface_function_none.k.v) == 4) begin : g_iface_function_none
  end else begin : g_iface_function_none
    $error("Wrong branch");
  end

  mid_iface_function_value m_iface_function_value ();
  if ($bits(m_iface_function_value.k.v) == 4) begin : g_iface_function_value
  end else begin : g_iface_function_value
    $error("Wrong branch");
  end

  mid_iface_function_type m_iface_function_type ();
  if ($bits(m_iface_function_type.k.v) == 4) begin : g_iface_function_type
  end else begin : g_iface_function_type
    $error("Wrong branch");
  end

  mid_iface_function_unrelated m_iface_function_unrelated ();
  if ($bits(m_iface_function_unrelated.k.v) == 4) begin : g_iface_function_unrelated
  end else begin : g_iface_function_unrelated
    $error("Wrong branch");
  end

  mid_pkgtype_direct_none m_pkgtype_direct_none ();
  if ($bits(m_pkgtype_direct_none.k.v) == 6) begin : g_pkgtype_direct_none
  end else begin : g_pkgtype_direct_none
    $error("Wrong branch");
  end

  mid_pkgtype_direct_value m_pkgtype_direct_value ();
  if ($bits(m_pkgtype_direct_value.k.v) == 6) begin : g_pkgtype_direct_value
  end else begin : g_pkgtype_direct_value
    $error("Wrong branch");
  end

  mid_pkgtype_direct_type m_pkgtype_direct_type ();
  if ($bits(m_pkgtype_direct_type.k.v) == 6) begin : g_pkgtype_direct_type
  end else begin : g_pkgtype_direct_type
    $error("Wrong branch");
  end

  mid_pkgtype_direct_unrelated m_pkgtype_direct_unrelated ();
  if ($bits(m_pkgtype_direct_unrelated.k.v) == 6) begin : g_pkgtype_direct_unrelated
  end else begin : g_pkgtype_direct_unrelated
    $error("Wrong branch");
  end

  mid_pkgtype_direct_iface m_pkgtype_direct_iface ();
  if ($bits(m_pkgtype_direct_iface.k.v) == 6) begin : g_pkgtype_direct_iface
  end else begin : g_pkgtype_direct_iface
    $error("Wrong branch");
  end

  mid_pkgtype_typedef_none m_pkgtype_typedef_none ();
  if ($bits(m_pkgtype_typedef_none.k.v) == 6) begin : g_pkgtype_typedef_none
  end else begin : g_pkgtype_typedef_none
    $error("Wrong branch");
  end

  mid_pkgtype_function_none m_pkgtype_function_none ();
  if ($bits(m_pkgtype_function_none.k.v) == 6) begin : g_pkgtype_function_none
  end else begin : g_pkgtype_function_none
    $error("Wrong branch");
  end

  mid_pkgtype_function_value m_pkgtype_function_value ();
  if ($bits(m_pkgtype_function_value.k.v) == 6) begin : g_pkgtype_function_value
  end else begin : g_pkgtype_function_value
    $error("Wrong branch");
  end

  mid_pkgtype_function_type m_pkgtype_function_type ();
  if ($bits(m_pkgtype_function_type.k.v) == 6) begin : g_pkgtype_function_type
  end else begin : g_pkgtype_function_type
    $error("Wrong branch");
  end

  mid_pkgtype_function_unrelated m_pkgtype_function_unrelated ();
  if ($bits(m_pkgtype_function_unrelated.k.v) == 6) begin : g_pkgtype_function_unrelated
  end else begin : g_pkgtype_function_unrelated
    $error("Wrong branch");
  end

  mid_pkgtype_function_iface m_pkgtype_function_iface ();
  if ($bits(m_pkgtype_function_iface.k.v) == 6) begin : g_pkgtype_function_iface
  end else begin : g_pkgtype_function_iface
    $error("Wrong branch");
  end

  mid_class_direct_none m_class_direct_none ();
  if ($bits(m_class_direct_none.k.v) == 7) begin : g_class_direct_none
  end else begin : g_class_direct_none
    $error("Wrong branch");
  end

  mid_class_direct_value m_class_direct_value ();
  if ($bits(m_class_direct_value.k.v) == 7) begin : g_class_direct_value
  end else begin : g_class_direct_value
    $error("Wrong branch");
  end

  mid_class_direct_type m_class_direct_type ();
  if ($bits(m_class_direct_type.k.v) == 7) begin : g_class_direct_type
  end else begin : g_class_direct_type
    $error("Wrong branch");
  end

  mid_class_direct_unrelated m_class_direct_unrelated ();
  if ($bits(m_class_direct_unrelated.k.v) == 7) begin : g_class_direct_unrelated
  end else begin : g_class_direct_unrelated
    $error("Wrong branch");
  end

  mid_class_direct_iface m_class_direct_iface ();
  if ($bits(m_class_direct_iface.k.v) == 7) begin : g_class_direct_iface
  end else begin : g_class_direct_iface
    $error("Wrong branch");
  end

  mid_class_typedef_none m_class_typedef_none ();
  if ($bits(m_class_typedef_none.k.v) == 7) begin : g_class_typedef_none
  end else begin : g_class_typedef_none
    $error("Wrong branch");
  end

  mid_class_function_none m_class_function_none ();
  if ($bits(m_class_function_none.k.v) == 7) begin : g_class_function_none
  end else begin : g_class_function_none
    $error("Wrong branch");
  end

  mid_class_function_value m_class_function_value ();
  if ($bits(m_class_function_value.k.v) == 7) begin : g_class_function_value
  end else begin : g_class_function_value
    $error("Wrong branch");
  end

  mid_class_function_type m_class_function_type ();
  if ($bits(m_class_function_type.k.v) == 7) begin : g_class_function_type
  end else begin : g_class_function_type
    $error("Wrong branch");
  end

  mid_class_function_unrelated m_class_function_unrelated ();
  if ($bits(m_class_function_unrelated.k.v) == 7) begin : g_class_function_unrelated
  end else begin : g_class_function_unrelated
    $error("Wrong branch");
  end

  mid_class_function_iface m_class_function_iface ();
  if ($bits(m_class_function_iface.k.v) == 7) begin : g_class_function_iface
  end else begin : g_class_function_iface
    $error("Wrong branch");
  end
  initial begin
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
