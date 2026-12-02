// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
`define D(n) class D``n extends Root; rand bit [6:0] v; constraint c {v < 7'd50;} endclass
`define D4(n) `D(n``0) `D(n``1) `D(n``2) `D(n``3)
`define D16(n) `D4(n``0) `D4(n``1) `D4(n``2) `D4(n``3)
`define R(n) begin D``n d; d = new; d.v.rand_mode(1); randomize_result = d.randomize(); `checkd(randomize_result, 1); end
`define R4(n) `R(n``0) `R(n``1) `R(n``2) `R(n``3)
`define R16(n) `R4(n``0) `R4(n``1) `R4(n``2) `R4(n``3)
// verilog_format: on

// Objects of a randomizable class hierarchy, most never randomized

class Root;
  int r;
endclass

class Comp extends Root;  // Never randomized
  int c;
endclass

class Field extends Root;  // As a register model field
  rand bit [62:0] value;
  int size = 62;
  constraint c_valid {value < (63'h1 << size);}
endclass

class Item extends Root;
  rand bit [6:0] a;
  rand bit [7:0] b;
  randc bit [2:0] rc;
  static rand bit [4:0] s;
  constraint c_sum {b == a + 1;}
  constraint c_a {a inside {[1 : 99]};}
  constraint c_three {a == 3;}
  constraint c_s {s inside {[2 : 12]};}
endclass

// Many randomized classes with rand_mode() of a hierarchy
`D16(0)
`D16(1)
`D16(2)
`D16(3)

class Holder extends Root;
  rand Item item;
  function new();
    item = new;
  endfunction
endclass

module t;
  initial begin
    Comp comp;
    Field field;
    Field fieldCopy;
    Item item;
    Item itemCopy;
    Holder holder;
    bit [7:0] cycle;
    bit [6:0] values[3];
    int x;
    int randomize_result;
    Comp comps[$];
    longint memStart;
    longint memEnd;
    longint statesStart;
    longint pendingStart;

    comp = new;
`ifdef VERILATOR
    // The randomizer an object holds is small until used
    `checkd($c32("(sizeof(VlRandomizer) <= sizeof(void*) + sizeof(std::vector<int>))"), 1);
`endif

    // Objects never randomized, of a hierarchy of many randomized classes, are small
    `R16(0)
    `R16(1)
    `R16(2)
    `R16(3)
`ifdef VERILATOR
    statesStart = $c64("VlRandomizer::statesCreated()");
    pendingStart = $c64("VlRandomizer::pendingAdded()");
    memStart = $c64("[]{ uint64_t peak, current; VlOs::memUsageBytes(peak, current); return current; }()");
    repeat (20000) begin
      comp = new;
      comps.push_back(comp);
    end
    memEnd = $c64("[]{ uint64_t peak, current; VlOs::memUsageBytes(peak, current); return current; }()");
    // None creates a randomizer state, nor records a registration before its first randomize()
    `checkd($c64("VlRandomizer::statesCreated()") - statesStart, 0);
    `checkd($c64("VlRandomizer::pendingAdded()") - pendingStart, 0);
    `checkd((memEnd - memStart) / longint'(comps.size()) < 4096, 1'b1);
    // Objects randomized create a state each
    repeat (10) begin
      item = new;
      randomize_result = item.randomize();
      `checkd(randomize_result, 1);
    end
    `checkd($c64("VlRandomizer::statesCreated()") - statesStart, 10);
`endif

    // A copy of a never randomized object randomizes its own variables
    field = new;
    fieldCopy = new field;
    fieldCopy.size = 5;
    randomize_result = fieldCopy.randomize();
    `checkd(randomize_result, 1);
    `checkd(fieldCopy.value < 32, 1'b1);
    `checkd(field.value, 0);
    randomize_result = field.randomize();
    `checkd(randomize_result, 1);

    // Constraint and rand modes set before the first randomize()
    item = new;
    item.c_three.constraint_mode(0);
    item.a.rand_mode(0);
    item.a = 41;
    randomize_result = item.randomize();
    `checkd(randomize_result, 1);
    `checkd(item.a, 41);
    `checkd(item.b, 42);

    // rand_mode(0) on a copy of a never randomized object, not on the original
    item = new;
    itemCopy = new item;
    itemCopy.a.rand_mode(0);
    itemCopy.a = 57;
    itemCopy.c_three.constraint_mode(0);
    randomize_result = itemCopy.randomize();
    `checkd(randomize_result, 1);
    `checkd(itemCopy.a, 57);
    `checkd(itemCopy.b, 58);
    `checkd(item.a, 0);
    randomize_result = item.randomize();
    `checkd(randomize_result, 1);
    `checkd(item.a, 3);
    `checkd(item.b, 4);

    // rand_mode(0) on the original of a copy of a randomized object, not on the copy
    item = new;
    randomize_result = item.randomize();
    `checkd(randomize_result, 1);
    itemCopy = new item;
    item.a.rand_mode(0);
    item.a = 20;
    item.c_three.constraint_mode(0);
    randomize_result = item.randomize();
    `checkd(randomize_result, 1);
    `checkd(item.a, 20);
    `checkd(item.b, 21);
    itemCopy.a = 0;
    randomize_result = itemCopy.randomize();
    `checkd(randomize_result, 1);
    `checkd(itemCopy.a, 3);
    `checkd(itemCopy.b, 4);

    // A copy made before the first randomize() gives the same values
    item = new;
    item.srandom(7);
    item.c_three.constraint_mode(0);
    itemCopy = new item;
    foreach (values[i]) begin
      randomize_result = item.randomize();
      `checkd(randomize_result, 1);
      values[i] = item.a;
    end
    foreach (values[i]) begin
      randomize_result = itemCopy.randomize();
      `checkd(randomize_result, 1);
      `checkd(itemCopy.a, values[i]);
    end

    // A randc cycle continues in a copy made after randomize()
    item = new;
    cycle = '0;
    repeat (4) begin
      randomize_result = item.randomize();
      `checkd(randomize_result, 1);
      cycle[item.rc] = 1'b1;
    end
    itemCopy = new item;
    repeat (4) begin
      randomize_result = itemCopy.randomize();
      `checkd(randomize_result, 1);
      `checkd(cycle[itemCopy.rc], 1'b0);
      cycle[itemCopy.rc] = 1'b1;
    end
    `checkd(cycle, 8'hff);

    // randomize() with as the first randomize(), then a randc cycle
    item = new;
    randomize_result = item.randomize() with {b == 4;};
    `checkd(randomize_result, 1);
    `checkd(item.a, 3);
    `checkd(item.b, 4);
    cycle = '0;
    cycle[item.rc] = 1'b1;
    repeat (7) begin
      randomize_result = item.randomize();
      `checkd(randomize_result, 1);
      `checkd(cycle[item.rc], 1'b0);
      cycle[item.rc] = 1'b1;
    end

    // A static rand variable randomized through two objects
    itemCopy = new;
    randomize_result = itemCopy.randomize();
    `checkd(randomize_result, 1);
    `checkd(Item::s inside {[2 : 12]}, 1'b1);
    randomize_result = item.randomize();
    `checkd(randomize_result, 1);
    `checkd(Item::s inside {[2 : 12]}, 1'b1);

    // A rand handle to a never randomized object
    holder = new;
    randomize_result = holder.randomize();
    `checkd(randomize_result, 1);
    `checkd(holder.item.a, 3);
    `checkd(holder.item.b, 4);

    // std::randomize() with constraints
    randomize_result = std::randomize(x) with {x inside {[10 : 12]};};
    `checkd(randomize_result, 1);
    `checkd(x inside {[10 : 12]}, 1'b1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
