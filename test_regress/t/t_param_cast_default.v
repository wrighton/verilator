// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Original #6281 reproducer: parameter passed via localparam variable
// vs. literal constant should resolve to the same specialization.
// Fixed by ParameterizedHierBlocks::areSame fallback (landed earlier).
class ClsIntDefault #(
    parameter int P = 32
);
  function int get_p;
    return P;
  endfunction
endclass

// Parameter with byte cast default value
class ClsByteCast #(
    parameter byte P = byte'(8)
);
  function byte get_p;
    return P;
  endfunction
endclass

// Parameter with int cast default value
class ClsIntCast #(
    parameter int P = int'(42)
);
  function int get_p;
    return P;
  endfunction
endclass

// Parameter with signed cast default value
class ClsSignedCast #(
    parameter int P = int'(-5)
);
  function int get_p;
    return P;
  endfunction
endclass

// Module with cast default (cell array test)
module sub #(
    parameter byte P = byte'(8)
);
  initial begin
    `checkd(P, 8);
  end
endmodule

// A value given to a parameter of a type declared in its module or interface, also through a
// chain of types, or a type of a package, class, type parameter or interface port, is the
// default only if equal to it as a value of that type
// verilator lint_off WIDTHEXPAND
module local_wide;
  typedef longint w_t;
  parameter w_t P = 32'hffff_ffff;
endmodule
package pkg_local;
  typedef longint w_t;
endpackage
module local_pkg_chain;
  typedef pkg_local::w_t w_t;
  parameter w_t P = 32'hffff_ffff;
endmodule
package pkg_cls;
  class K;
    typedef longint kt;
  endclass
endpackage
module local_cls_chain;
  typedef pkg_cls::K::kt w_t;
  parameter w_t P = 32'hffff_ffff;
endmodule
module local_tparam_chain;
  parameter type T = longint;
  typedef T w_t;
  parameter w_t P = 32'hffff_ffff;
endmodule
module local_chain;
  typedef longint w_t;
  typedef w_t w2_t;
  parameter w2_t P = 32'hffff_ffff;
endmodule
interface local_wide_ifc;
  typedef longint w_t;
  parameter w_t P = 32'hffff_ffff;
endinterface
// verilator lint_on WIDTHEXPAND
interface local_nibble_ifc;
  typedef bit [3:0] n_t;
  parameter n_t P = 4'hf;
endinterface
interface local_port_ifc;
  parameter type T = int;
  typedef T d_t;
endinterface
// verilator lint_off WIDTHEXPAND
module local_port (
    local_port_ifc b
);
  typedef b.d_t w_t;
  parameter w_t P = 0;
endmodule
// verilator lint_on WIDTHEXPAND
module local_port_mid;
  local_port_ifc #(.T(longint)) b ();
  local_port #(.P(-1)) a (.b(b));
endmodule
// A function of a type parameter reads this instance's type
module local_func_tparam;
  parameter type T = byte;
  function automatic int f();
    return $bits(T);
  endfunction
  typedef bit [f()-1:0] n_t;
  parameter n_t P = 0;
endmodule
interface local_dep_ifc;
  parameter int W = 4;
  typedef bit [W-1:0] n_t;
  parameter n_t P = 4'hf;
endinterface

module t;
  // Original #6281 case: localparam variable vs. literal constant
  localparam int WIDTH = 32;
  ClsIntDefault #(32) orig_a;
  ClsIntDefault #(WIDTH) orig_b;

  // Byte cast default: #() and #(8) should be same type
  ClsByteCast #() byte_a;
  ClsByteCast #(8) byte_b;

  // Int cast default: #() and #(42) should be same type
  ClsIntCast #() int_a;
  ClsIntCast #(42) int_b;

  // Signed cast default: #() and #(-5) should be same type
  ClsSignedCast #() signed_a;
  ClsSignedCast #(-5) signed_b;

  // Multiple instances (template mutation safety)
  ClsByteCast #() multi_a;
  ClsByteCast #(8) multi_b;
  ClsByteCast #() multi_c;
  ClsByteCast #(8) multi_d;

  // Module with cast default
  sub #() sub_default ();
  sub #(8) sub_explicit ();

  local_wide #(.P(-1)) local_wide_m1 ();
  local_chain #(.P(-1)) local_chain_m1 ();
  local_pkg_chain #(.P(-1)) local_pkg_chain_m1 ();
  local_cls_chain #(.P(-1)) local_cls_chain_m1 ();
  local_tparam_chain #(.P(-1)) local_tparam_chain_m1 ();
  local_port_ifc #(.T(longint)) local_port_b ();
  local_port #(.P(-1)) local_port_a (.b(local_port_b));
  local_port #(.P(-1)) local_port_late (.b(local_port_late_b));
  local_port_ifc #(.T(longint)) local_port_late_b ();
  local_port_mid local_port_mid_u ();
  local_func_tparam #(
      .T(int),
      .P(256)
  ) local_func_int_256 ();
  local_wide_ifc #(.P(-1)) local_wide_ifc_m1 ();
  local_nibble_ifc #(.P(15)) local_nibble_15 ();
  local_nibble_ifc #(.P(4'(15))) local_nibble_4_15 ();
  local_dep_ifc #(.P(15)) local_dep_15 ();
  // A type whose range reads a parameter takes this instance's value of it, so a default too wide
  // for it is not reported
  local_dep_ifc #(
      .W(2),
      .P(3)
  ) local_dep_2_3 ();
  virtual local_nibble_ifc local_nibble_vif;
  virtual local_dep_ifc local_dep_vif;
  initial begin
    `checkd(local_wide_m1.P, -1);
    `checkd(local_chain_m1.P, -1);
    `checkd(local_pkg_chain_m1.P, -1);
    `checkd(local_cls_chain_m1.P, -1);
    `checkd(local_tparam_chain_m1.P, -1);
    `checkd(local_port_a.P, -1);
    `checkd($bits(local_port_a.P), 64);
    `checkd(local_port_late.P, -1);
    `checkd(local_port_mid_u.a.P, -1);
    `checkd(local_func_int_256.P, 256);
    `checkd(local_wide_ifc_m1.P, -1);
    local_nibble_vif = local_nibble_15;
    local_nibble_vif = local_nibble_4_15;
    local_dep_vif = local_dep_15;
    `checkd(local_dep_2_3.P, 3);
    `checkd($bits(local_dep_2_3.P), 2);
  end

  initial begin
    orig_a = new;
    orig_b = orig_a;
    `checkd(orig_b.get_p(), 32);

    byte_a = new;
    byte_b = byte_a;
    `checkd(byte_a.get_p(), 8);
    `checkd(byte_b.get_p(), 8);

    int_a = new;
    int_b = int_a;
    `checkd(int_a.get_p(), 42);
    `checkd(int_b.get_p(), 42);

    signed_a = new;
    signed_b = signed_a;
    `checkd(signed_a.get_p(), -5);
    `checkd(signed_b.get_p(), -5);

    multi_a = new;
    multi_b = multi_a;
    multi_c = multi_a;
    multi_d = multi_a;
    `checkd(multi_d.get_p(), 8);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
