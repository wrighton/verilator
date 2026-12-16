// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Class scopes through a typedef that a parameterized base class also declares, as another class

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

package pkg;
  typedef Holder XP;
endpackage

import pkg::*;

typedef Holder XS;

// In a static function
class BaseS #(
    int K = 1
);
  typedef Other XS;
endclass

class DerivedS extends BaseS #(2);
  static function int f();
    return XS::C#(5)::N;
  endfunction
endclass

// In an automatic function
class DerivedA extends BaseS #(2);
  function int f();
    return XS::C#(5)::N;
  endfunction
endclass

// With a base class localparam
class BaseK #(
    int K = 1
);
  typedef Other XS;
  localparam int KK = K;
endclass

class DerivedK extends BaseK #(2);
  static function int f();
    return XS::C#(5)::N;
  endfunction
endclass

// The outer typedef from an imported package
class BaseP #(
    int K = 1
);
  typedef Other XP;
endclass

class DerivedP extends BaseP #(2);
  static function int f();
    return XP::C#(5)::N;
  endfunction
endclass

// The base class declared before the outer typedef
class BaseO #(
    int K = 1
);
  typedef Other XO;
endclass

typedef Holder XO;

class DerivedO extends BaseO #(2);
  static function int f();
    return XO::C#(5)::N;
  endfunction
endclass

module t;
  initial begin
    automatic DerivedA a = new;
    $display("%0d %0d %0d %0d %0d", DerivedS::f(), a.f(), DerivedK::f(), DerivedP::f(),
             DerivedO::f());
  end
endmodule
