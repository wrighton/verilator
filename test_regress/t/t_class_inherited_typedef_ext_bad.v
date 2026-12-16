// DESCRIPTION: Verilator: Package-qualified specialization in a class extending a non-class
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

package pkg;
  class Item #(
      int N = 1
  );
    localparam int W = N;
  endclass
endpackage

class Derived #(
    type T = int
) extends T;
  function int f();
    return pkg::Item#(3)::W;
  endfunction
endclass

module t;
  Derived d;
endmodule
