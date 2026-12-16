// DESCRIPTION: Verilator: Specialization qualified by a name an inherited typedef hides
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

package scope_pkg;
  class Item #(
      int N = 1
  );
  endclass
endpackage

class Holder;
  class Item #(
      int N = 1
  );
  endclass
endclass

class Base #(
    type T = int
);
  typedef Holder scope_pkg;
endclass

class Derived extends Base #(int);
  scope_pkg::Item #(3) item;
endclass

class Middle extends Base #(int);
endclass

class GrandChild extends Middle;
  scope_pkg::Item #(6) item;
endclass

class Outer extends Base #(int);
  class Inner;
    scope_pkg::Item #(7) item;
  endclass
endclass

class ArgBox #(
    type U = int
);
  U value;
endclass

class ArgUser extends Base #(int);
  ArgBox #(scope_pkg::Item #(8)) box;
endclass

class NestBase #(
    int K = 1
);
  class scope_pkg;
    class Item #(
        int N = 1
    );
    endclass
  endclass
endclass

class NestUser extends NestBase #(1);
  scope_pkg::Item #(9) item;
endclass

class Root;
  typedef Holder scope_pkg;
endclass

// A base given by a type parameter
class Mixin #(
    type T = Root
) extends T;
  scope_pkg::Item #(4) item;
endclass

class TypeOfBase #(
    int K = 1
);
  static Holder holder;
  typedef type (holder) scope_pkg;
endclass

class TypeOfUser extends TypeOfBase #(1);
  scope_pkg::Item #(5) item;
endclass

module t;
  Derived d;
  Mixin m;
  TypeOfUser u;
  GrandChild g;
  Outer::Inner inner;
  ArgUser a;
  NestUser n;
endmodule
