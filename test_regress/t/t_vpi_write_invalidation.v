// DESCRIPTION: Verilator: Readers of public read-write variables under -fvpi-write-invalidation
// give the same results as without the option (the test driver compares both runs with one
// golden file); only the number of times the readers run differs
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input int in,
    input int inEff,
    output int obsTop,
    output int obsA,
    output int obsB,
    output int obsWide,
    output int obsArr,
    output int obsCpp,
    output int obsForce,
    output int obsDpi,
    output int obsTime,
    output int obsKeep,
    output int obsDep,
    output int obsPart,
    output int obsFlat,
    output int obsWr,
    output int obsTrig,
    output int obsHelp,
    output int obsCls,
    output int obsPair,
    output int obsHold,
    output int obsLoop,
    output int obsFeed,
    output int obsMix,
    output int obsSeed,
    output int obsRef,
    output int obsCyc
);
  // Counts the runs of a reader; declared pure, so its result depends on its arguments alone
  import "DPI-C" pure function int count(int which, int value);

  // Written only through the VPI: its reader runs when the VPI wrote into the model
  int pubTop  /*verilator public_flat_rw*/ = 1;
  assign obsTop = count(0, pubTop) * 3 + 1;

  // Sibling instances, each with a variable written only through the VPI
  sub #(.ID(1)) u_a (.o(obsA));
  sub #(.ID(2)) u_b (.o(obsB));

  logic [94:0] pubWide  /*verilator public_flat_rw*/ = '0;
  assign obsWide = pubWide[94:63] ^ pubWide[31:0];

  int pubArr[4]  /*verilator public_flat_rw*/ = '{1, 2, 3, 4};
  assign obsArr = pubArr[0] + 2 * pubArr[1] + 3 * pubArr[2] + 4 * pubArr[3];

  // Also declared public for C++, which may write it directly
  // verilator lint_off UNOPTPUBLIC
  int pubCpp  /*verilator public*/  /*verilator public_flat_rw*/ = 5;
  // verilator lint_on UNOPTPUBLIC
  assign obsCpp = count(3, pubCpp) * 2;

  // Also declared public_flat, which C++ may write directly
  int pubFlat  /*verilator public_flat*/  /*verilator public_flat_rw*/ = 9;
  assign obsFlat = pubFlat * 4;

  // Written by logic and by C++ (a deposit), which the logic overwrites
  int pubSrc  /*verilator public_flat_rw*/ = 2;
  // verilator lint_off UNOPTPUBLIC
  int pubWr  /*verilator public*/  /*verilator public_flat_rw*/;
  // verilator lint_on UNOPTPUBLIC
  assign pubWr = pubSrc * 2;
  assign obsWr = pubWr + 1;

  // Forced and released through the VPI
  int pubForce  /*verilator forceable*/  /*verilator public_flat_rw*/ = 6;
  assign obsForce = pubForce + 100;

  // Written by a DPI export
  int pubDpi  /*verilator public_flat_rw*/ = 7;
  export "DPI-C" function set_dpi;
  function void set_dpi(int value);
    pubDpi = value;
  endfunction
  assign obsDpi = pubDpi + 7;

  // Written by a DPI export through a function it calls
  int pubHelp  /*verilator public_flat_rw*/ = 3;
  export "DPI-C" function set_help;
  function void set_help(int value);
    help(value);
  endfunction
  function automatic void help(int value);
    pubHelp = value;
  endfunction
  assign obsHelp = pubHelp + 1;

  // Written by a class method at a clock edge
  int pubCls  /*verilator public_flat_rw*/ = 1;
  class Writer;
    static function void set(int value);
      pubCls = value;
    endfunction
  endclass
  always_ff @(posedge clk) Writer::set(pubCls + 2);
  assign obsCls = pubCls * 10;

  // Both written through the VPI by a DPI import during an evaluation
  import "DPI-C" context function void poke_pair(int value);
  int pubGo  /*verilator public_flat_rw*/ = 0;
  int pubA2  /*verilator public_flat_rw*/ = 0;
  int pubB2  /*verilator public_flat_rw*/ = 0;
  always_comb if (pubGo == 1) poke_pair(7);
  always_comb if (pubB2 == 99) $display("pubB2 99");
  int left;
  int right;
  assign left = pubA2 + 1;
  assign right = pubB2 + 1;
  assign obsPair = left * 100 + right;

  // Read together with a member of a class object
  class Holder;
    int v = 40;
  endclass
  Holder holder = new;
  int pubHold  /*verilator public_flat_rw*/ = 2;
  assign obsHold = holder.v + pubHold;

  // Read in a loop whose bound only the VPI writes
  int pubN  /*verilator public_flat_rw*/ = 3;
  int loopSum;
  always_comb begin
    loopSum = 0;
    for (int i = 0; i < pubN; ++i) begin
      if (i == 5) break;
      loopSum += i + 1;
    end
  end
  assign obsLoop = loopSum;

  // Feeding, through other logic, logic with an effect
  int pubFeed  /*verilator public_flat_rw*/ = 4;
  int feedMid;
  assign feedMid = pubFeed + 1;
  always_comb if (feedMid == 99) $display("feedMid 99");
  assign obsFeed = feedMid;

  // Read together with a private variable a DPI export writes through a class method
  int privMix = 2;
  class Setter;
    static function void set(int value);
      privMix = value;
    endfunction
  endclass
  export "DPI-C" function set_priv;
  function void set_priv(int value);
    Setter::set(value);
  endfunction
  int pubMix  /*verilator public_flat_rw*/ = 3;
  assign obsMix = pubMix + privMix;

  // Written by a class method through a reference argument at a clock edge, and by C++
  class Bumper;
    static function void bump(ref int value);
      value += 10;
    endfunction
  endclass
  int pubRef  /*verilator public_flat_rw*/ = 1;
  always_ff @(posedge clk) Bumper::bump(pubRef);
  assign obsRef = pubRef + 100;

  // Read together with the random seed
  int pubSeed  /*verilator public_flat_rw*/ = 1;
  assign obsSeed = pubSeed + $get_initial_random_seed();

  // Read by logic with an effect, which runs at every evaluation without the option
  int pubEff  /*verilator public_flat_rw*/ = 0;
  always_comb if (pubEff != 0) $display("pubEff %0d", pubEff);

  // A top level input read by logic with an effect
  always_comb if (inEff != 0) $display("inEff %0d", inEff);

  // Read with the time, which advances between evaluations
  int pubTime  /*verilator public_flat_rw*/ = 8;
  assign obsTime = pubTime + int'($time);

  // Read by logic that keeps state
  keep_latch u_keep (.q(obsKeep));
  keep_partial u_part (.lat(obsPart));

  // Written by the design from a top level input, and deposited into through the VPI
  int pubDep  /*verilator public_flat_rw*/;
  assign pubDep = in + 1;
  assign obsDep = pubDep * 2;

  // Read with whether an event was triggered in the current time step
  event ev;
  always_ff @(posedge clk) ->ev;
  int pubTrig  /*verilator public_flat_rw*/ = 5;
  assign obsTrig = pubTrig + (ev.triggered ? 100 : 0);

  // Clocked logic reading a variable written only through the VPI
  int cyc = 0;
  always_ff @(posedge clk) cyc <= cyc + pubTop;
  assign obsCyc = cyc;
endmodule

module sub #(
    parameter int ID = 0
) (
    output int o
);
`ifdef TEST_HIER
  /*verilator hier_block*/
`endif
  import "DPI-C" pure function int count(int which, int value);
  int pubSub  /*verilator public_flat_rw*/ = ID * 10;
  assign o = count(ID, pubSub) + ID;
endmodule

// A latch adding to its own output, which is not an input of it (IEEE 1800-2023 9.2.2.3)
module keep_latch (
    output int q
);
  int pubKeep  /*verilator public_flat_rw*/ = 0;
  always_latch begin
    if (pubKeep < 0) q = 0;
    if (pubKeep > 0) q = q + pubKeep;
  end
endmodule

// A latch reading the upper bits of a variable, which its write of a bit leaves unchanged
module keep_partial (
    output int lat
);
  int pubPart  /*verilator public_flat_rw*/ = 0;
  // verilator lint_off UNOPTFLAT
  int q = 32'h100;
  // verilator lint_on UNOPTFLAT
  always_latch begin
    q[0] = pubPart[0];
    if (pubPart > 0) lat = q;
  end
endmodule
