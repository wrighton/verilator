// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

module t;
  typedef struct {int id;} entry_t;
  typedef union {
    int id;
    int tag;
  } shared_t;
  typedef enum {
    RED,
    GREEN
  } color_t;
  class Item;
  endclass

  // Unpacked struct elements, each method on each container
  initial begin
    entry_t fixed_entries[2];
    entry_t dyn_entries[];
    entry_t queued_entries[$];
    entry_t assoc_entries[int];
    entry_t wildcard_entries[*];
    entry_t selected[$];
    int indices[$];
    fixed_entries.sort();
    dyn_entries.rsort();
    selected = queued_entries.min();
    selected = fixed_entries.max();
    selected = queued_entries.unique();
    indices = dyn_entries.unique_index ();
    selected = assoc_entries.min();
    selected = assoc_entries.unique();
    indices = assoc_entries.unique_index ();
    selected = wildcard_entries.max();
    selected = wildcard_entries.unique();
    if (indices.size() != 0) `stop;
  end

  // Other element types without relational operators
  initial begin
    shared_t shared_entries[$];
    Item items[$];
    int pairs[$][2];
    chandle handles[$];
    event events[$];
    shared_entries.sort();
    items.rsort();
    pairs.sort();
    handles.sort();
    events.rsort();
  end

  // A 'with' clause supplies the key
  initial begin
    entry_t entries[$];
    entry_t selected[$];
    int indices[$];
    entries.sort() with (item.id);
    entries.rsort() with (item.id);
    selected = entries.min() with (item.id);
    selected = entries.max() with (item.id);
    selected = entries.unique() with (item.id);
    indices = entries.unique_index () with (item.id);
    if (indices.size() != 0) `stop;
    entries.reverse();
  end

  // Element types with relational operators
  initial begin
    struct packed {int id;} packed_entries[$];
    color_t colors[$];
    string names[$];
    real values[$];
    int scalars[$];
    packed_entries.sort();
    colors.rsort();
    names = names.unique();
    values = values.max();
    scalars = scalars.min();
  end

  // One warning per call site across specializations
  sub #(.T(entry_t)) u_entry ();
  sub #(.T(shared_t)) u_shared ();

  // Suppressed in source
  initial begin
    entry_t waived[$];
    /* verilator lint_off ARRAYWITH */
    waived.sort();
    /* verilator lint_on ARRAYWITH */
  end
endmodule

module sub #(
    parameter type T = int
);
  initial begin
    T entries[$];
    entries.sort();
  end
endmodule
