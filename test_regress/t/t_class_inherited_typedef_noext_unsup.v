// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Class scopes through a typedef an enclosing class's base also declares, as another class, in
// the parameter ports and the body of a nested class template without 'extends'

class Holder;
  class C #(
      int P = 1
  );
    localparam int N = P;
  endclass
endclass

class Other;
  class C #(
      int P = 1
  );
    localparam int N = P + 100;
  endclass
endclass

typedef Holder X;

class Base #(
    int K = 1
);
  typedef Other X;
endclass

class Outer extends Base #(2);
  class Inner #(
      int V = X::C#(5)::N
  );
    localparam int W = X::C#(6)::N;
  endclass
  static function int f();
    return Inner#()::V + Inner#()::W;
  endfunction
endclass

module t;
  initial $display("%0d", Outer::f());
endmodule
