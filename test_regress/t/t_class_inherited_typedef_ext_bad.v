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

class CycleA #(
    int K = 1
) extends CycleB #(1);
endclass

class CycleB #(
    int K = 1
) extends CycleA #(1);
endclass

class CycleUser extends CycleA #(1);
  absent_pkg::Item #(3) item;
endclass

interface class LatticeA0 #(
    int K = 1
);
endclass

interface class LatticeB0 #(
    int K = 1
);
endclass

interface class LatticeA1 #(
    int K = 1
) extends LatticeA0#(K), LatticeB0#(K);
endclass

interface class LatticeB1 #(
    int K = 1
) extends LatticeA0#(K), LatticeB0#(K);
endclass

interface class LatticeA2 #(
    int K = 1
) extends LatticeA1#(K), LatticeB1#(K);
endclass

interface class LatticeB2 #(
    int K = 1
) extends LatticeA1#(K), LatticeB1#(K);
endclass

interface class LatticeA3 #(
    int K = 1
) extends LatticeA2#(K), LatticeB2#(K);
endclass

interface class LatticeB3 #(
    int K = 1
) extends LatticeA2#(K), LatticeB2#(K);
endclass

interface class LatticeA4 #(
    int K = 1
) extends LatticeA3#(K), LatticeB3#(K);
endclass

interface class LatticeB4 #(
    int K = 1
) extends LatticeA3#(K), LatticeB3#(K);
endclass

interface class LatticeA5 #(
    int K = 1
) extends LatticeA4#(K), LatticeB4#(K);
endclass

interface class LatticeB5 #(
    int K = 1
) extends LatticeA4#(K), LatticeB4#(K);
endclass

interface class LatticeA6 #(
    int K = 1
) extends LatticeA5#(K), LatticeB5#(K);
endclass

interface class LatticeB6 #(
    int K = 1
) extends LatticeA5#(K), LatticeB5#(K);
endclass

interface class LatticeA7 #(
    int K = 1
) extends LatticeA6#(K), LatticeB6#(K);
endclass

interface class LatticeB7 #(
    int K = 1
) extends LatticeA6#(K), LatticeB6#(K);
endclass

interface class LatticeA8 #(
    int K = 1
) extends LatticeA7#(K), LatticeB7#(K);
endclass

interface class LatticeB8 #(
    int K = 1
) extends LatticeA7#(K), LatticeB7#(K);
endclass

interface class LatticeA9 #(
    int K = 1
) extends LatticeA8#(K), LatticeB8#(K);
endclass

interface class LatticeB9 #(
    int K = 1
) extends LatticeA8#(K), LatticeB8#(K);
endclass

interface class LatticeA10 #(
    int K = 1
) extends LatticeA9#(K), LatticeB9#(K);
endclass

interface class LatticeB10 #(
    int K = 1
) extends LatticeA9#(K), LatticeB9#(K);
endclass

interface class LatticeA11 #(
    int K = 1
) extends LatticeA10#(K), LatticeB10#(K);
endclass

interface class LatticeB11 #(
    int K = 1
) extends LatticeA10#(K), LatticeB10#(K);
endclass

interface class LatticeA12 #(
    int K = 1
) extends LatticeA11#(K), LatticeB11#(K);
endclass

interface class LatticeB12 #(
    int K = 1
) extends LatticeA11#(K), LatticeB11#(K);
endclass

interface class LatticeA13 #(
    int K = 1
) extends LatticeA12#(K), LatticeB12#(K);
endclass

interface class LatticeB13 #(
    int K = 1
) extends LatticeA12#(K), LatticeB12#(K);
endclass

interface class LatticeA14 #(
    int K = 1
) extends LatticeA13#(K), LatticeB13#(K);
endclass

interface class LatticeB14 #(
    int K = 1
) extends LatticeA13#(K), LatticeB13#(K);
endclass

interface class LatticeA15 #(
    int K = 1
) extends LatticeA14#(K), LatticeB14#(K);
endclass

interface class LatticeB15 #(
    int K = 1
) extends LatticeA14#(K), LatticeB14#(K);
endclass

interface class LatticeA16 #(
    int K = 1
) extends LatticeA15#(K), LatticeB15#(K);
endclass

interface class LatticeB16 #(
    int K = 1
) extends LatticeA15#(K), LatticeB15#(K);
endclass

interface class LatticeA17 #(
    int K = 1
) extends LatticeA16#(K), LatticeB16#(K);
endclass

interface class LatticeB17 #(
    int K = 1
) extends LatticeA16#(K), LatticeB16#(K);
endclass

interface class LatticeA18 #(
    int K = 1
) extends LatticeA17#(K), LatticeB17#(K);
endclass

interface class LatticeB18 #(
    int K = 1
) extends LatticeA17#(K), LatticeB17#(K);
endclass

interface class LatticeA19 #(
    int K = 1
) extends LatticeA18#(K), LatticeB18#(K);
endclass

interface class LatticeB19 #(
    int K = 1
) extends LatticeA18#(K), LatticeB18#(K);
endclass

interface class LatticeA20 #(
    int K = 1
) extends LatticeA19#(K), LatticeB19#(K);
endclass

interface class LatticeB20 #(
    int K = 1
) extends LatticeA19#(K), LatticeB19#(K);
endclass

interface class LatticeA21 #(
    int K = 1
) extends LatticeA20#(K), LatticeB20#(K);
endclass

interface class LatticeB21 #(
    int K = 1
) extends LatticeA20#(K), LatticeB20#(K);
endclass

interface class LatticeA22 #(
    int K = 1
) extends LatticeA21#(K), LatticeB21#(K);
endclass

interface class LatticeB22 #(
    int K = 1
) extends LatticeA21#(K), LatticeB21#(K);
endclass

interface class LatticeA23 #(
    int K = 1
) extends LatticeA22#(K), LatticeB22#(K);
endclass

interface class LatticeB23 #(
    int K = 1
) extends LatticeA22#(K), LatticeB22#(K);
endclass

interface class LatticeA24 #(
    int K = 1
) extends LatticeA23#(K), LatticeB23#(K);
endclass

interface class LatticeB24 #(
    int K = 1
) extends LatticeA23#(K), LatticeB23#(K);
endclass

interface class LatticeA25 #(
    int K = 1
) extends LatticeA24#(K), LatticeB24#(K);
endclass

interface class LatticeB25 #(
    int K = 1
) extends LatticeA24#(K), LatticeB24#(K);
endclass

interface class LatticeA26 #(
    int K = 1
) extends LatticeA25#(K), LatticeB25#(K);
endclass

interface class LatticeB26 #(
    int K = 1
) extends LatticeA25#(K), LatticeB25#(K);
endclass

interface class LatticeA27 #(
    int K = 1
) extends LatticeA26#(K), LatticeB26#(K);
endclass

interface class LatticeB27 #(
    int K = 1
) extends LatticeA26#(K), LatticeB26#(K);
endclass

interface class LatticeA28 #(
    int K = 1
) extends LatticeA27#(K), LatticeB27#(K);
endclass

interface class LatticeB28 #(
    int K = 1
) extends LatticeA27#(K), LatticeB27#(K);
endclass

interface class LatticeA29 #(
    int K = 1
) extends LatticeA28#(K), LatticeB28#(K);
endclass

interface class LatticeB29 #(
    int K = 1
) extends LatticeA28#(K), LatticeB28#(K);
endclass

// Each class of a lattice is searched once for a name no class declares
interface class LatticeTop extends LatticeA29#(1), LatticeB29#(1);
  typedef absent_lattice_pkg::Item#(3) item_t;
endclass

module t;
  Derived d;
  CycleUser cycle_user;
  LatticeTop::item_t lattice_item;
endmodule
