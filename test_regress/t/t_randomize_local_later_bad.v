// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// 'local::' outside 'randomize() with', in a class first linked from the
// 'randomize() with' of a class before it

typedef class Later;

class User;
  Later l;
  int v;
  function int go();
    l = new;
    return l.randomize() with {a == local::v;};
  endfunction
endclass

class Later;
  rand int a;
  int z;
  function int legal(int n);
    return this.randomize() with {a == local::n;};
  endfunction
  function void f();
    z = local::a;  // Illegal (IEEE 1800-2023 18.7.1)
  endfunction
endclass

module t;
  User u;
  initial begin
    u = new;
    $finish;
  end
endmodule
