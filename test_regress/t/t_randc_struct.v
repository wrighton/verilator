// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A randc member of an unpacked struct cycles in each instance of the struct (IEEE 1800-2023
// 18.4), randomized by randomize() or by std::randomize()

typedef enum bit [1:0] {
  RED,
  GREEN,
  BLUE
} color_t;

typedef struct {
  randc bit [1:0] cyc;
  randc color_t color;
  randc bit [1:0] pair[2];
  rand bit [3:0] value;
} item_t;

typedef struct {
  rand item_t inner;
  bit [3:0] keep;
} outer_t;

// Wider than the implemented cycles of 32 bits: randomized as rand
typedef struct {
  randc bit [32:0] w33;
  randc bit [62:0] w63;
  randc bit [63:0] w64;
} wide_t;

class Wide;
  rand wide_t wide;
endclass

// An enum cycles whatever the width of its values, under a constraint too
typedef enum bit [39:0] {
  W0 = 40'h1,
  W1 = 40'h10_0000_0000,
  W2 = 40'h3,
  W3 = 40'h4
} wide_enum_t;

typedef struct {randc wide_enum_t e;} wide_enum_s_t;

class WideEnum;
  rand wide_enum_s_t s;
  constraint c {s.e != W3;}
endclass

class Items;
  rand item_t item;
  rand item_t fixed[3];
  rand item_t queue[$];
  rand outer_t outer;
  function new();
    item_t init;
    queue.push_back(init);
    queue.push_back(init);
  endfunction
endclass

// A constraint on the randc member
class Constrained;
  rand item_t item;
  rand item_t fixed[2];
  constraint c {
    item.cyc != 3;
    foreach (fixed[i]) fixed[i].cyc != 0;
  }
endclass

// Classes extending one class each cycle its inherited members
class ItemsBase;
  rand item_t item;
endclass

class ItemsX extends ItemsBase;
endclass

class ItemsY extends ItemsBase;
endclass

// A randc packed struct cycles as one integral value, as a member or as array elements
typedef struct packed {
  bit p;
  bit q;
} pair_t;

typedef struct {randc pair_t pair;} packed_item_t;

class PackedItems;
  rand packed_item_t item;
  randc pair_t fixed[2];
endclass

module t;
  // Values of a window of draws of one cycle, by instance
  bit seen[8][4];
  int repeats;

  function automatic void see(int inst, bit [1:0] value);
    if (seen[inst][value]) ++repeats;
    seen[inst][value] = 1;
  endfunction

  initial begin
    int randomize_result;
    automatic Items items = new;
    automatic Items colors = new;
    automatic Constrained constrained = new;
    static item_t arg;
    static item_t args[2];
    static item_t carg;
    static wide_t warg;

    repeats = 0;
    repeat (6) begin
      seen = '{default: 0};
      repeat (4) begin
        randomize_result = items.randomize();
        `checkd(randomize_result, 1);
        see(0, items.item.cyc);
        see(1, items.item.pair[0]);
        see(2, items.item.pair[1]);
        foreach (items.fixed[i]) see(3 + i, items.fixed[i].cyc);
        see(6, items.queue[1].cyc);
        see(7, items.outer.inner.cyc);
      end
    end
    `checkd(repeats, 0);

    repeat (6) begin
      seen = '{default: 0};
      repeat (3) begin
        randomize_result = colors.randomize();
        `checkd(randomize_result, 1);
        see(0, colors.item.color);
      end
    end
    `checkd(repeats, 0);

    repeat (6) begin
      seen = '{default: 0};
      repeat (3) begin
        randomize_result = constrained.randomize();
        `checkd(randomize_result, 1);
        if (constrained.item.cyc == 3) `stop;
        see(0, constrained.item.cyc);
        foreach (constrained.fixed[i]) begin
          if (constrained.fixed[i].cyc == 0) `stop;
          see(1 + i, constrained.fixed[i].cyc);
        end
      end
    end
    `checkd(repeats, 0);

    repeat (6) begin
      seen = '{default: 0};
      repeat (4) begin
        randomize_result = std::randomize(arg);
        `checkd(randomize_result, 1);
        see(0, arg.cyc);
        randomize_result = std::randomize(args);
        `checkd(randomize_result, 1);
        foreach (args[i]) see(1 + i, args[i].cyc);
      end
    end
    `checkd(repeats, 0);

    repeat (6) begin
      seen = '{default: 0};
      repeat (3) begin
        randomize_result = std::randomize(carg) with {carg.cyc != 3;};
        `checkd(randomize_result, 1);
        if (carg.cyc == 3) `stop;
        see(0, carg.cyc);
      end
    end
    `checkd(repeats, 0);

    begin
      automatic Wide wides = new;
      automatic wide_t prev;
      int changed;
      changed = 0;
      repeat (10) begin
        prev = wides.wide;
        randomize_result = wides.randomize();
        `checkd(randomize_result, 1);
        if (wides.wide.w33 != prev.w33 && wides.wide.w63 != prev.w63
            && wides.wide.w64 != prev.w64)
          ++changed;
        prev = warg;
        randomize_result = std::randomize(warg);
        `checkd(randomize_result, 1);
        if (warg.w33 != prev.w33 && warg.w63 != prev.w63 && warg.w64 != prev.w64) ++changed;
      end
      if (changed < 18) `stop;
    end

    begin
      automatic WideEnum wide_enums = new;
      repeat (6) begin
        seen = '{default: 0};
        repeat (3) begin
          randomize_result = wide_enums.randomize();
          `checkd(randomize_result, 1);
          if (wide_enums.s.e == W3) `stop;
          see(0, wide_enums.s.e == W0 ? 0 : wide_enums.s.e == W1 ? 1 : 2);
        end
      end
      `checkd(repeats, 0);
    end

    begin
      automatic ItemsX items_x = new;
      automatic ItemsY items_y = new;
      repeat (6) begin
        seen = '{default: 0};
        repeat (4) begin
          randomize_result = items_x.randomize();
          `checkd(randomize_result, 1);
          see(0, items_x.item.cyc);
          randomize_result = items_y.randomize();
          `checkd(randomize_result, 1);
          see(1, items_y.item.cyc);
        end
      end
      `checkd(repeats, 0);
    end

    begin
      automatic PackedItems packed_items = new;
      repeat (6) begin
        seen = '{default: 0};
        repeat (4) begin
          randomize_result = packed_items.randomize();
          `checkd(randomize_result, 1);
          see(0, packed_items.item.pair);
          foreach (packed_items.fixed[i]) see(1 + i, packed_items.fixed[i]);
        end
      end
      `checkd(repeats, 0);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
