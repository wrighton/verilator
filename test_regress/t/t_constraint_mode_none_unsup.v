// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class StaticOnly;
  rand int m_x;
  static constraint c_x {m_x < 5;}
endclass

class Base;
  int m_y;
endclass

class Derived extends Base;
  rand int m_z;
  constraint c_z {m_z < 5;}
endclass

module t;
  initial begin
    static StaticOnly so = new;
    static Derived der = new;
    static Base base = der;
    // Unsupported: only static constraints
    so.constraint_mode(0);
    // Unsupported: constraints only in a derived class
    base.constraint_mode(0);
  end
endmodule
