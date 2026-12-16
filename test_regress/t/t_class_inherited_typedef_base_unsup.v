// DESCRIPTION: Verilator: Specialization qualified by a name resolved in another scope later
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Holder;
  class Item #(
      int N = 1
  );
  endclass
endclass

class Base #(
    type T = int
);
  typedef Holder scope_name;
endclass

class Derived extends Base #(int);
  scope_name::Item #(3) item;
endclass

package typeof_name;
  class Item #(
      int N = 1
  );
  endclass
endpackage

class LocalNameBase #(
    type T = int
);
  local int typeof_name;
endclass

class TypeofLocalUser extends LocalNameBase #(int);
  static Holder holder;
  // A nearer typedef of the type of a variable
  function void f();
    typedef type (holder) typeof_name;
    typeof_name::Item #(26) item;
  endfunction
endclass

class OwnTypeofUser extends Base #(int);
  static Holder holder;
  typedef type (holder) typeof_name;
  typeof_name::Item #(24) item;
endclass

module t;
  Derived d;
  TypeofLocalUser typeof_local_user;
  OwnTypeofUser own_typeof_user;
endmodule
