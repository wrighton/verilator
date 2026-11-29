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
// The rows read correctly once a type read in place refers to the specialization's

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
module kq_mparam_typedef_type #(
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
module mid_mparam_typedef_type;
  mbus mb ();
  kq_mparam_typedef_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_mparam_typedef_unrelated #(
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
module mid_mparam_typedef_unrelated;
  mbus mb ();
  kq_mparam_typedef_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_mparam_typedef_iface #(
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
module mid_mparam_typedef_iface;
  mbus #(.W(5)) mb ();
  kq_mparam_typedef_iface k (.b(mb));
endmodule
module kq_tparam_direct_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  T v;
endmodule
module mid_tparam_direct_value;
  mbus mb ();
  kq_tparam_direct_value #(.P(12)) k (.b(mb));
endmodule
module kq_tparam_direct_unrelated #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  T v;
endmodule
module mid_tparam_direct_unrelated;
  mbus mb ();
  kq_tparam_direct_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_tparam_direct_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  T v;
endmodule
module mid_tparam_direct_iface;
  mbus #(.W(5)) mb ();
  kq_tparam_direct_iface k (.b(mb));
endmodule
module kq_tparam_typedef_value #(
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
module mid_tparam_typedef_value;
  mbus mb ();
  kq_tparam_typedef_value #(.P(12)) k (.b(mb));
endmodule
module kq_tparam_typedef_unrelated #(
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
module mid_tparam_typedef_unrelated;
  mbus mb ();
  kq_tparam_typedef_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_tparam_typedef_iface #(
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
module mid_tparam_typedef_iface;
  mbus #(.W(5)) mb ();
  kq_tparam_typedef_iface k (.b(mb));
endmodule
module kq_pkg_typedef_value #(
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
module mid_pkg_typedef_value;
  mbus mb ();
  kq_pkg_typedef_value #(.P(12)) k (.b(mb));
endmodule
module kq_pkg_typedef_type #(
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
module mid_pkg_typedef_type;
  mbus mb ();
  kq_pkg_typedef_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_pkg_typedef_unrelated #(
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
module mid_pkg_typedef_unrelated;
  mbus mb ();
  kq_pkg_typedef_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_pkg_typedef_iface #(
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
module mid_pkg_typedef_iface;
  mbus #(.W(5)) mb ();
  kq_pkg_typedef_iface k (.b(mb));
endmodule
module kq_local_typedef_type #(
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
module mid_local_typedef_type;
  mbus mb ();
  kq_local_typedef_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_local_typedef_unrelated #(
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
module mid_local_typedef_unrelated;
  mbus mb ();
  kq_local_typedef_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_local_typedef_iface #(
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
module mid_local_typedef_iface;
  mbus #(.W(5)) mb ();
  kq_local_typedef_iface k (.b(mb));
endmodule
module kq_fixed_typedef_value #(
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
module mid_fixed_typedef_value;
  mbus mb ();
  kq_fixed_typedef_value #(.P(12)) k (.b(mb));
endmodule
module kq_fixed_typedef_type #(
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
module mid_fixed_typedef_type;
  mbus mb ();
  kq_fixed_typedef_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_fixed_typedef_unrelated #(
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
module mid_fixed_typedef_unrelated;
  mbus mb ();
  kq_fixed_typedef_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_fixed_typedef_iface #(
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
module mid_fixed_typedef_iface;
  mbus #(.W(5)) mb ();
  kq_fixed_typedef_iface k (.b(mb));
endmodule
module kq_iface_typedef_value #(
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
module mid_iface_typedef_value;
  mbus mb ();
  kq_iface_typedef_value #(.P(12)) k (.b(mb));
endmodule
module kq_iface_typedef_type #(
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
module mid_iface_typedef_type;
  mbus mb ();
  kq_iface_typedef_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_iface_typedef_unrelated #(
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
module mid_iface_typedef_unrelated;
  mbus mb ();
  kq_iface_typedef_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_pkgtype_typedef_value #(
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
module mid_pkgtype_typedef_value;
  mbus mb ();
  kq_pkgtype_typedef_value #(.P(12)) k (.b(mb));
endmodule
module kq_pkgtype_typedef_type #(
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
module mid_pkgtype_typedef_type;
  mbus mb ();
  kq_pkgtype_typedef_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_pkgtype_typedef_unrelated #(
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
module mid_pkgtype_typedef_unrelated;
  mbus mb ();
  kq_pkgtype_typedef_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_pkgtype_typedef_iface #(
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
module mid_pkgtype_typedef_iface;
  mbus #(.W(5)) mb ();
  kq_pkgtype_typedef_iface k (.b(mb));
endmodule
module kq_class_typedef_value #(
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
module mid_class_typedef_value;
  mbus mb ();
  kq_class_typedef_value #(.P(12)) k (.b(mb));
endmodule
module kq_class_typedef_type #(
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
module mid_class_typedef_type;
  mbus mb ();
  kq_class_typedef_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_class_typedef_unrelated #(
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
module mid_class_typedef_unrelated;
  mbus mb ();
  kq_class_typedef_unrelated #(.Q(3)) k (.b(mb));
endmodule
module kq_class_typedef_iface #(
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
module mid_class_typedef_iface;
  mbus #(.W(5)) mb ();
  kq_class_typedef_iface k (.b(mb));
endmodule

module t;

  mid_mparam_typedef_type m_mparam_typedef_type ();
  if ($bits(m_mparam_typedef_type.k.v) == 9) begin : g_mparam_typedef_type
  end else begin : g_mparam_typedef_type
    $error("Wrong branch");
  end

  mid_mparam_typedef_unrelated m_mparam_typedef_unrelated ();
  if ($bits(m_mparam_typedef_unrelated.k.v) == 9) begin : g_mparam_typedef_unrelated
  end else begin : g_mparam_typedef_unrelated
    $error("Wrong branch");
  end

  mid_mparam_typedef_iface m_mparam_typedef_iface ();
  if ($bits(m_mparam_typedef_iface.k.v) == 9) begin : g_mparam_typedef_iface
  end else begin : g_mparam_typedef_iface
    $error("Wrong branch");
  end

  mid_tparam_direct_value m_tparam_direct_value ();
  if ($bits(m_tparam_direct_value.k.v) == 2) begin : g_tparam_direct_value
  end else begin : g_tparam_direct_value
    $error("Wrong branch");
  end

  mid_tparam_direct_unrelated m_tparam_direct_unrelated ();
  if ($bits(m_tparam_direct_unrelated.k.v) == 2) begin : g_tparam_direct_unrelated
  end else begin : g_tparam_direct_unrelated
    $error("Wrong branch");
  end

  mid_tparam_direct_iface m_tparam_direct_iface ();
  if ($bits(m_tparam_direct_iface.k.v) == 2) begin : g_tparam_direct_iface
  end else begin : g_tparam_direct_iface
    $error("Wrong branch");
  end

  mid_tparam_typedef_value m_tparam_typedef_value ();
  if ($bits(m_tparam_typedef_value.k.v) == 2) begin : g_tparam_typedef_value
  end else begin : g_tparam_typedef_value
    $error("Wrong branch");
  end

  mid_tparam_typedef_unrelated m_tparam_typedef_unrelated ();
  if ($bits(m_tparam_typedef_unrelated.k.v) == 2) begin : g_tparam_typedef_unrelated
  end else begin : g_tparam_typedef_unrelated
    $error("Wrong branch");
  end

  mid_tparam_typedef_iface m_tparam_typedef_iface ();
  if ($bits(m_tparam_typedef_iface.k.v) == 2) begin : g_tparam_typedef_iface
  end else begin : g_tparam_typedef_iface
    $error("Wrong branch");
  end

  mid_pkg_typedef_value m_pkg_typedef_value ();
  if ($bits(m_pkg_typedef_value.k.v) == 6) begin : g_pkg_typedef_value
  end else begin : g_pkg_typedef_value
    $error("Wrong branch");
  end

  mid_pkg_typedef_type m_pkg_typedef_type ();
  if ($bits(m_pkg_typedef_type.k.v) == 6) begin : g_pkg_typedef_type
  end else begin : g_pkg_typedef_type
    $error("Wrong branch");
  end

  mid_pkg_typedef_unrelated m_pkg_typedef_unrelated ();
  if ($bits(m_pkg_typedef_unrelated.k.v) == 6) begin : g_pkg_typedef_unrelated
  end else begin : g_pkg_typedef_unrelated
    $error("Wrong branch");
  end

  mid_pkg_typedef_iface m_pkg_typedef_iface ();
  if ($bits(m_pkg_typedef_iface.k.v) == 6) begin : g_pkg_typedef_iface
  end else begin : g_pkg_typedef_iface
    $error("Wrong branch");
  end

  mid_local_typedef_type m_local_typedef_type ();
  if ($bits(m_local_typedef_type.k.v) == 10) begin : g_local_typedef_type
  end else begin : g_local_typedef_type
    $error("Wrong branch");
  end

  mid_local_typedef_unrelated m_local_typedef_unrelated ();
  if ($bits(m_local_typedef_unrelated.k.v) == 10) begin : g_local_typedef_unrelated
  end else begin : g_local_typedef_unrelated
    $error("Wrong branch");
  end

  mid_local_typedef_iface m_local_typedef_iface ();
  if ($bits(m_local_typedef_iface.k.v) == 10) begin : g_local_typedef_iface
  end else begin : g_local_typedef_iface
    $error("Wrong branch");
  end

  mid_fixed_typedef_value m_fixed_typedef_value ();
  if ($bits(m_fixed_typedef_value.k.v) == 5) begin : g_fixed_typedef_value
  end else begin : g_fixed_typedef_value
    $error("Wrong branch");
  end

  mid_fixed_typedef_type m_fixed_typedef_type ();
  if ($bits(m_fixed_typedef_type.k.v) == 5) begin : g_fixed_typedef_type
  end else begin : g_fixed_typedef_type
    $error("Wrong branch");
  end

  mid_fixed_typedef_unrelated m_fixed_typedef_unrelated ();
  if ($bits(m_fixed_typedef_unrelated.k.v) == 5) begin : g_fixed_typedef_unrelated
  end else begin : g_fixed_typedef_unrelated
    $error("Wrong branch");
  end

  mid_fixed_typedef_iface m_fixed_typedef_iface ();
  if ($bits(m_fixed_typedef_iface.k.v) == 5) begin : g_fixed_typedef_iface
  end else begin : g_fixed_typedef_iface
    $error("Wrong branch");
  end

  mid_iface_typedef_value m_iface_typedef_value ();
  if ($bits(m_iface_typedef_value.k.v) == 4) begin : g_iface_typedef_value
  end else begin : g_iface_typedef_value
    $error("Wrong branch");
  end

  mid_iface_typedef_type m_iface_typedef_type ();
  if ($bits(m_iface_typedef_type.k.v) == 4) begin : g_iface_typedef_type
  end else begin : g_iface_typedef_type
    $error("Wrong branch");
  end

  mid_iface_typedef_unrelated m_iface_typedef_unrelated ();
  if ($bits(m_iface_typedef_unrelated.k.v) == 4) begin : g_iface_typedef_unrelated
  end else begin : g_iface_typedef_unrelated
    $error("Wrong branch");
  end

  mid_pkgtype_typedef_value m_pkgtype_typedef_value ();
  if ($bits(m_pkgtype_typedef_value.k.v) == 6) begin : g_pkgtype_typedef_value
  end else begin : g_pkgtype_typedef_value
    $error("Wrong branch");
  end

  mid_pkgtype_typedef_type m_pkgtype_typedef_type ();
  if ($bits(m_pkgtype_typedef_type.k.v) == 6) begin : g_pkgtype_typedef_type
  end else begin : g_pkgtype_typedef_type
    $error("Wrong branch");
  end

  mid_pkgtype_typedef_unrelated m_pkgtype_typedef_unrelated ();
  if ($bits(m_pkgtype_typedef_unrelated.k.v) == 6) begin : g_pkgtype_typedef_unrelated
  end else begin : g_pkgtype_typedef_unrelated
    $error("Wrong branch");
  end

  mid_pkgtype_typedef_iface m_pkgtype_typedef_iface ();
  if ($bits(m_pkgtype_typedef_iface.k.v) == 6) begin : g_pkgtype_typedef_iface
  end else begin : g_pkgtype_typedef_iface
    $error("Wrong branch");
  end

  mid_class_typedef_value m_class_typedef_value ();
  if ($bits(m_class_typedef_value.k.v) == 7) begin : g_class_typedef_value
  end else begin : g_class_typedef_value
    $error("Wrong branch");
  end

  mid_class_typedef_type m_class_typedef_type ();
  if ($bits(m_class_typedef_type.k.v) == 7) begin : g_class_typedef_type
  end else begin : g_class_typedef_type
    $error("Wrong branch");
  end

  mid_class_typedef_unrelated m_class_typedef_unrelated ();
  if ($bits(m_class_typedef_unrelated.k.v) == 7) begin : g_class_typedef_unrelated
  end else begin : g_class_typedef_unrelated
    $error("Wrong branch");
  end

  mid_class_typedef_iface m_class_typedef_iface ();
  if ($bits(m_class_typedef_iface.k.v) == 7) begin : g_class_typedef_iface
  end else begin : g_class_typedef_iface
    $error("Wrong branch");
  end
  initial begin
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
