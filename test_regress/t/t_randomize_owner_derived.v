// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Classes derived from global constraint owners, which inherit their constraints, randomized
// alone or after objects of the base classes

class Leaf;
  rand bit [6:0] x;
endclass

class Mid;
  rand Leaf l;
  rand bit [6:0] v;
  constraint c {v == l.x;}
  function new(Leaf s);
    l = s;
  endfunction
endclass

// Its constraint reads a member object it solves; the other's constraint reads its own leaf
class Top;
  rand Mid m1;
  rand Mid m2;
  constraint c {m1.l.x < 7'd10;}
  function new;
    Leaf s1 = new;
    Leaf s2 = new;
    m1 = new(s1);
    m2 = new(s2);
  endfunction
endclass

class TopDerived extends Top;
endclass

// As Top, both member objects holding the same leaf
class SharedTop;
  rand Mid m1;
  rand Mid m2;
  Leaf s;
  constraint c {m1.l.x < 7'd10;}
  function new;
    s = new;
    m1 = new(s);
    m2 = new(s);
  endfunction
endclass

class SharedTopDerived extends SharedTop;
endclass

class Provider;
  rand bit [6:0] x;
  constraint c {x == 7'd2;}
endclass

class ProviderBase;
endclass

class ProviderHolder extends ProviderBase;
  rand Provider provider;
endclass

// Its constraint reads, through a handle that is not rand, an object its member object holds
class SizeOwner;
  rand Leaf leaf;
  rand ProviderBase holder;
  Provider alias_provider;
  rand bit [6:0] data[];
  constraint c {
    leaf.x == 7'd1;
    data.size() == 32'(alias_provider.x);
  }
  function new;
    ProviderHolder h = new;
    h.provider = new;
    leaf = new;
    holder = h;
    alias_provider = h.provider;
  endfunction
endclass

class SizeOwnerDerived extends SizeOwner;
endclass

module t;
  initial begin
    TopDerived td;
    SharedTopDerived std;
    SizeOwnerDerived sd;
    int result;
    td = new;
    std = new;
    sd = new;
`ifdef TEST_BASE_FIRST
    begin
      Top tb;
      SharedTop stb;
      SizeOwner sb;
      tb = new;
      stb = new;
      sb = new;
      for (int i = 0; i < 8; ++i) begin
        result = tb.randomize();
        `checkd(result, 1);
        `checkd(tb.m1.l.x < 10, 1);
        `checkd(tb.m1.v, tb.m1.l.x);
        `checkd(tb.m2.v, tb.m2.l.x);
        result = stb.randomize();
        `checkd(result, 1);
        `checkd(stb.s.x < 10, 1);
        `checkd(stb.m1.v, stb.s.x);
        `checkd(stb.m2.v, stb.s.x);
        sb.alias_provider.x = 7'd1;
        result = sb.randomize();
        `checkd(result, 1);
        `checkd(sb.data.size(), 2);
      end
    end
`endif
    for (int i = 0; i < 8; ++i) begin
      result = td.randomize();
      `checkd(result, 1);
      `checkd(td.m1.l.x < 10, 1);
      `checkd(td.m1.v, td.m1.l.x);
      `checkd(td.m2.v, td.m2.l.x);
      result = std.randomize();
      `checkd(result, 1);
      `checkd(std.s.x < 10, 1);
      `checkd(std.m1.v, std.s.x);
      `checkd(std.m2.v, std.s.x);
      sd.alias_provider.x = 7'd1;
      result = sd.randomize();
      `checkd(result, 1);
      `checkd(sd.data.size(), 2);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
