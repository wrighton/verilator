// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of a class share the one cycle of a static randc variable (IEEE 1800-2023
// 18.4.2), as an ID several transaction objects take in turn

class Id;
  randc static bit [3:0] id;
endclass

class IdCon;
  randc static bit [3:0] id;
  rand bit [3:0] x;
  constraint c {
    x < 8;
    id != 15;
  }
endclass

// Each specialization of a parameterized class is a class of its own
class IdParam #(int W = 4);
  randc static bit [W-1:0] id;
endclass

// With a solve of the array sizes first
class IdSized;
  randc static bit [2:0] id;
  rand bit [3:0] d[];
  constraint c {d.size() inside {[1 : 3]};}
endclass

// Not randomized until its rand_mode() is on
class IdOff;
  randc static bit [3:0] id;
  rand bit [3:0] x;
  constraint c {x < 8;}
endclass

// Objects of the class held by rand handles: one value in each call of the holder
class IdHolder;
  rand Id a[2];
  rand Id b[1];
  function new;
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

class Item;
  rand bit [3:0] v;
endclass

class ItemOver extends Item;
  constraint c_over {v > 10;}
endclass

// A guarded read of a handle in the constraints of a class with a static randc variable
class Guarded;
  randc static bit [3:0] id;
  rand Item h;
  constraint c {if (h != null) h.v < 12;}
endclass

module t;
  // Whether each of n values was taken once, in the last n values given to add()
  bit [15:0] seen;
  int count;
  task automatic add(bit [3:0] v, int n);
    `checkd(seen[v], 1'b0);
    seen[v] = 1'b1;
    ++count;
    if (count % n == 0) seen = 0;
  endtask

  initial begin
    automatic Id ids[4];
    automatic IdCon cons[4];
    automatic Id late;
    automatic IdParam #(4) p4[2];
    automatic IdParam #(3) p3[2];
    automatic Guarded g[2];
    automatic IdSized sized[2];
    automatic IdOff off[2];
    automatic IdHolder holder = new;
    automatic ItemOver over = new;
    automatic Item base = new;
    automatic int randomize_result;
    automatic bit [3:0] held;
    foreach (ids[i]) ids[i] = new;
    foreach (cons[i]) cons[i] = new;
    foreach (p4[i]) p4[i] = new;
    foreach (p3[i]) p3[i] = new;
    foreach (g[i]) g[i] = new;
    foreach (sized[i]) sized[i] = new;
    foreach (off[i]) off[i] = new;

    // Objects taking turns, one value each
    seen = 0;
    count = 0;
    repeat (2) begin
      for (int k = 0; k < 16; ++k) begin
        randomize_result = ids[k % 4].randomize();
        `checkd(randomize_result, 1);
        add(Id::id, 16);
      end
    end
    // Each object several values in a row
    for (int i = 0; i < 4; ++i) begin
      repeat (4) begin
        randomize_result = ids[i].randomize();
        `checkd(randomize_result, 1);
        add(Id::id, 16);
      end
    end
    // An object made in the middle of a cycle continues it
    repeat (8) begin
      randomize_result = ids[0].randomize();
      `checkd(randomize_result, 1);
      add(Id::id, 16);
    end
    late = new;
    repeat (8) begin
      randomize_result = late.randomize();
      `checkd(randomize_result, 1);
      add(Id::id, 16);
    end

    // With constraints: the cycle of the values they allow
    seen = 0;
    count = 0;
    repeat (2) begin
      for (int k = 0; k < 15; ++k) begin
        randomize_result = cons[k % 4].randomize();
        `checkd(randomize_result, 1);
        `checkd(IdCon::id != 15, 1'b1);
        add(IdCon::id, 15);
      end
    end
    // A failed call keeps the cycle
    for (int k = 0; k < 7; ++k) begin
      randomize_result = cons[k % 4].randomize();
      `checkd(randomize_result, 1);
      add(IdCon::id, 15);
    end
    held = IdCon::id;
    randomize_result = cons[1].randomize() with {x > 8;};
    `checkd(randomize_result, 0);
    `checkd(IdCon::id, held);
    for (int k = 0; k < 8; ++k) begin
      randomize_result = cons[k % 4].randomize();
      `checkd(randomize_result, 1);
      add(IdCon::id, 15);
    end
    // rand_mode() of a static variable is the one of all objects (IEEE 1800-2023 18.8)
    cons[0].id.rand_mode(0);
    held = IdCon::id;
    for (int k = 0; k < 4; ++k) begin
      randomize_result = cons[k].randomize();
      `checkd(randomize_result, 1);
      `checkd(IdCon::id, held);
    end
    cons[2].id.rand_mode(1);
    for (int k = 0; k < 15; ++k) begin
      randomize_result = cons[k % 4].randomize();
      `checkd(randomize_result, 1);
      add(IdCon::id, 15);
    end

    // Specializations
    seen = 0;
    count = 0;
    for (int k = 0; k < 32; ++k) begin
      randomize_result = p4[k % 2].randomize();
      `checkd(randomize_result, 1);
      add(IdParam#(4)::id, 16);
      if (k % 4 == 0) begin
        randomize_result = p3[k % 2].randomize();
        `checkd(randomize_result, 1);
      end
    end
    seen = 0;
    count = 0;
    for (int k = 0; k < 16; ++k) begin
      randomize_result = p3[k % 2].randomize();
      `checkd(randomize_result, 1);
      add(4'(IdParam#(3)::id), 8);
    end

    // Held objects
    seen = 0;
    count = 0;
    for (int k = 0; k < 32; ++k) begin
      randomize_result = holder.randomize();
      `checkd(randomize_result, 1);
      add(Id::id, 16);
      `checkd(holder.a[0].id, Id::id);
    end

    // Sizes solved first
    seen = 0;
    count = 0;
    for (int k = 0; k < 16; ++k) begin
      randomize_result = sized[k % 2].randomize();
      `checkd(randomize_result, 1);
      add(4'(IdSized::id), 8);
    end

    // Off from the start, then on
    off[0].id.rand_mode(0);
    for (int k = 0; k < 4; ++k) begin
      randomize_result = off[k % 2].randomize();
      `checkd(randomize_result, 1);
      `checkd(IdOff::id, 0);
    end
    off[1].id.rand_mode(1);
    seen = 0;
    count = 0;
    for (int k = 0; k < 32; ++k) begin
      randomize_result = off[k % 2].randomize();
      `checkd(randomize_result, 1);
      add(IdOff::id, 16);
    end

    // Guarded handle: null, of a derived class with an overriding constraint, of the class
    seen = 0;
    count = 0;
    g[1].h = over;
    for (int k = 0; k < 32; ++k) begin
      if (k == 16) g[1].h = base;
      randomize_result = g[k % 2].randomize();
      `checkd(randomize_result, 1);
      add(Guarded::id, 16);
      if (k % 2 == 1) `checkd(g[1].h.v < 12, 1'b1);
      if (k % 2 == 1 && k < 16) `checkd(over.v > 10, 1'b1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
