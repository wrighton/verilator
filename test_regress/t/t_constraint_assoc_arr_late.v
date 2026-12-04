// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  rand bit [6:0] f;
  rand bit [14:0] g;
} OddEntry;

class LateKeys;
  rand OddEntry values[int];
  rand OddEntry named[string];
  rand bit [6:0] scalars[int];

  constraint c_values {
    values[11].f == 71;
    values[-11].f == 72;
    named["k"].f == 73;
    scalars[-3] == 74;
  }
endclass

class LateBase;
  rand OddEntry values[int];
  rand bit [6:0] x;

  constraint c_x {x < 7'd100;}
endclass

class LateDerived extends LateBase;
  constraint c_values {values[-7].f == 77;}
endclass

class LateSibling extends LateBase;
  constraint c_values {values[-7].f == 78;}
endclass

class LateUnique;
  rand bit [2:0] values[int];

  constraint c_unique {unique {values};}
  constraint c_range {foreach (values[i]) values[i] < 3'd3;}
endclass

module t;
  initial begin
    automatic int ok;
    automatic int g_changed = 0;

    // Test: elements added after construction are randomized
    repeat (20) begin
      automatic LateKeys late = new;
      late.values[11] = '{f: 39, g: 0};
      late.values[-11] = '{f: 39, g: 0};
      late.named["k"] = '{f: 39, g: 0};
      late.scalars[-3] = 39;
      ok = late.randomize();
      `checkd(ok, 1)
      `checkd(late.values.size(), 2)
      `checkd(late.values[11].f, 71)
      `checkd(late.values[-11].f, 72)
      `checkd(late.named.size(), 1)
      `checkd(late.named["k"].f, 73)
      `checkd(late.scalars.size(), 1)
      `checkd(late.scalars[-3], 74)
      if (late.values[11].g != 0) ++g_changed;
    end
    if (g_changed < 15) `stop;

    // Test: removed, re-inserted and copied elements
    begin
      automatic LateKeys late = new;
      automatic LateKeys late_copy;
      automatic OddEntry other[int];
      automatic bit [14:0] g_before;
      late.values[11] = '{f: 1, g: 0};
      late.values[-11] = '{f: 1, g: 0};
      late.named["k"] = '{f: 1, g: 0};
      late.scalars[-3] = 0;
      late.scalars[4] = 0;
      ok = late.randomize();
      `checkd(ok, 1)
      late.values.delete(11);
      late.scalars.delete(4);
      other[1] = '{f: 3, g: 5};
      late.values[11] = '{f: 39, g: 0};
      ok = late.randomize();
      `checkd(ok, 1)
      `checkd(late.values[11].f, 71)
      `checkd(other[1].f, 3)
      `checkd(other[1].g, 5)
      late.values[12] = '{f: 39, g: 0};
      late.scalars[4] = 0;
      late_copy = new late;
      `checkd(late_copy.scalars.size(), 2)
      g_before = late.values[12].g;
      late_copy.values[11].f = 0;
      ok = late_copy.randomize();
      `checkd(ok, 1)
      `checkd(late_copy.values[11].f, 71)
      `checkd(late.values[12].g, g_before)
    end

    // Test: arrays left out of the solve keep their values, then rejoin it
    begin
      automatic LateKeys late = new;
      late.values[11] = '{f: 71, g: 6};
      late.values[-11] = '{f: 72, g: 8};
      late.named["k"] = '{f: 0, g: 0};
      late.scalars[-3] = 74;
      late.values.rand_mode(0);
      late.scalars.rand_mode(0);
      ok = late.randomize();
      `checkd(ok, 1)
      `checkd(late.values[11].g, 6)
      `checkd(late.values[-11].g, 8)
      `checkd(late.named["k"].f, 73)
      late.values.rand_mode(1);
      late.scalars.rand_mode(1);
      late.named["k"] = '{f: 0, g: 0};
      ok = late.randomize(named);
      `checkd(ok, 1)
      `checkd(late.values[11].g, 6)
      `checkd(late.named["k"].f, 73)
      late.values[11].f = 0;
      late.values[12] = '{f: 0, g: 0};
      ok = late.randomize();
      `checkd(ok, 1)
      `checkd(late.values[11].f, 71)
      `checkd(late.values.size(), 3)
    end

    // Test: array declared in a base class without constraints on it
    begin
      automatic LateBase base_obj = new;
      automatic OddEntry other[int];
      base_obj.values[1] = '{f: 0, g: 0};
      ok = base_obj.randomize();
      `checkd(ok, 1)
      base_obj.values.delete(1);
      other[1] = '{f: 11, g: 22};
      ok = base_obj.randomize();
      `checkd(ok, 1)
      `checkd(other[1].f, 11)
      `checkd(other[1].g, 22)
    end

    // Test: array declared in a base class, constrained in two derived classes
    begin
      automatic LateDerived derived_obj = new;
      automatic LateSibling sibling_obj = new;
      automatic LateBase derived_base = derived_obj;
      derived_obj.values[-7] = '{f: 0, g: 0};
      ok = derived_base.randomize();
      `checkd(ok, 1)
      `checkd(derived_obj.values[-7].f, 77)
      sibling_obj.values[-7] = '{f: 0, g: 0};
      ok = sibling_obj.randomize();
      `checkd(ok, 1)
      `checkd(sibling_obj.values[-7].f, 78)
    end

    // Test: unique constraint written before any other reference
    begin
      automatic LateUnique unique_obj = new;
      for (int i = 1; i <= 3; ++i) unique_obj.values[i] = 0;
      repeat (5) begin
        ok = unique_obj.randomize();
        `checkd(ok, 1)
        if (unique_obj.values[1] == unique_obj.values[2]
            || unique_obj.values[1] == unique_obj.values[3]
            || unique_obj.values[2] == unique_obj.values[3]) `stop;
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
