// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

package Qual;
  typedef int T;
endpackage

// Specializations of a parameterized class naming themselves as their base,
// so their superclasses never begin with an original base class
// (IEEE 1800-2023 8.13)
class RecursiveValueCls #(
    int N = 7
) extends RecursiveValueCls #(N);
  Qual::T val;
endclass

class RecursiveTypeCls #(
    type T = int
) extends RecursiveTypeCls #(T);
endclass

class RecursiveDefaultCls #(
    int N = 7
) extends RecursiveDefaultCls #(7);
endclass

module t;
  RecursiveValueCls #(11) value_cls = new;
  RecursiveTypeCls #(byte) type_cls = new;
  RecursiveDefaultCls #(11) default_cls = new;
endmodule
