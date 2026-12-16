// DESCRIPTION: Verilator: Specialization qualified by a name only a base class declares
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

module t;
  Derived d;
endmodule
