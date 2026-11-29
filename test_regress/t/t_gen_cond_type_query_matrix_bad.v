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
// The rows that cannot be read correctly yet, which reading in place got wrong or failed on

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
module kq_mparam_direct_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [P-1:0] v;
endmodule
module mid_mparam_direct_value;
  mbus mb ();
  kq_mparam_direct_value #(.P(12)) k (.b(mb));
endmodule
module kq_mparam_typedef_value #(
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
module mid_mparam_typedef_value;
  mbus mb ();
  kq_mparam_typedef_value #(.P(12)) k (.b(mb));
endmodule
module kq_mparam_function_value #(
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
module mid_mparam_function_value;
  mbus mb ();
  kq_mparam_function_value #(.P(12)) k (.b(mb));
endmodule
module kq_tparam_direct_type #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  T v;
endmodule
module mid_tparam_direct_type;
  mbus mb ();
  kq_tparam_direct_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_tparam_typedef_type #(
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
module mid_tparam_typedef_type;
  mbus mb ();
  kq_tparam_typedef_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_tparam_function_type #(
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
module mid_tparam_function_type;
  mbus mb ();
  kq_tparam_function_type #(.T(logic [10:0])) k (.b(mb));
endmodule
module kq_local_direct_value #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [L-1:0] v;
endmodule
module mid_local_direct_value;
  mbus mb ();
  kq_local_direct_value #(.P(12)) k (.b(mb));
endmodule
module kq_local_typedef_value #(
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
module mid_local_typedef_value;
  mbus mb ();
  kq_local_typedef_value #(.P(12)) k (.b(mb));
endmodule
module kq_local_function_value #(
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
module mid_local_function_value;
  mbus mb ();
  kq_local_function_value #(.P(12)) k (.b(mb));
endmodule
module kq_iface_direct_iface #(
    parameter int P = 9,
    parameter int Q = 1,
    parameter type T = logic [1:0]
) (
    mbus b
);
  localparam int L = P + 1;
  logic [$bits(b.d)-1:0] v;
endmodule
module mid_iface_direct_iface;
  mbus #(.W(5)) mb ();
  kq_iface_direct_iface k (.b(mb));
endmodule
module kq_iface_typedef_iface #(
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
module mid_iface_typedef_iface;
  mbus #(.W(5)) mb ();
  kq_iface_typedef_iface k (.b(mb));
endmodule
module kq_iface_function_iface #(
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
module mid_iface_function_iface;
  mbus #(.W(5)) mb ();
  kq_iface_function_iface k (.b(mb));
endmodule

module t;

  mid_mparam_direct_value m_mparam_direct_value ();
  if ($bits(m_mparam_direct_value.k.v) == 12) begin : g_mparam_direct_value
  end else begin : g_mparam_direct_value
    $error("Wrong branch");
  end

  mid_mparam_typedef_value m_mparam_typedef_value ();
  if ($bits(m_mparam_typedef_value.k.v) == 12) begin : g_mparam_typedef_value
  end else begin : g_mparam_typedef_value
    $error("Wrong branch");
  end

  mid_mparam_function_value m_mparam_function_value ();
  if ($bits(m_mparam_function_value.k.v) == 12) begin : g_mparam_function_value
  end else begin : g_mparam_function_value
    $error("Wrong branch");
  end

  mid_tparam_direct_type m_tparam_direct_type ();
  if ($bits(m_tparam_direct_type.k.v) == 11) begin : g_tparam_direct_type
  end else begin : g_tparam_direct_type
    $error("Wrong branch");
  end

  mid_tparam_typedef_type m_tparam_typedef_type ();
  if ($bits(m_tparam_typedef_type.k.v) == 11) begin : g_tparam_typedef_type
  end else begin : g_tparam_typedef_type
    $error("Wrong branch");
  end

  mid_tparam_function_type m_tparam_function_type ();
  if ($bits(m_tparam_function_type.k.v) == 11) begin : g_tparam_function_type
  end else begin : g_tparam_function_type
    $error("Wrong branch");
  end

  mid_local_direct_value m_local_direct_value ();
  if ($bits(m_local_direct_value.k.v) == 13) begin : g_local_direct_value
  end else begin : g_local_direct_value
    $error("Wrong branch");
  end

  mid_local_typedef_value m_local_typedef_value ();
  if ($bits(m_local_typedef_value.k.v) == 13) begin : g_local_typedef_value
  end else begin : g_local_typedef_value
    $error("Wrong branch");
  end

  mid_local_function_value m_local_function_value ();
  if ($bits(m_local_function_value.k.v) == 13) begin : g_local_function_value
  end else begin : g_local_function_value
    $error("Wrong branch");
  end

  mid_iface_direct_iface m_iface_direct_iface ();
  if ($bits(m_iface_direct_iface.k.v) == 5) begin : g_iface_direct_iface
  end else begin : g_iface_direct_iface
    $error("Wrong branch");
  end

  mid_iface_typedef_iface m_iface_typedef_iface ();
  if ($bits(m_iface_typedef_iface.k.v) == 5) begin : g_iface_typedef_iface
  end else begin : g_iface_typedef_iface
    $error("Wrong branch");
  end

  mid_iface_function_iface m_iface_function_iface ();
  if ($bits(m_iface_function_iface.k.v) == 5) begin : g_iface_function_iface
  end else begin : g_iface_function_iface
    $error("Wrong branch");
  end
endmodule
