// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef struct {
    int id;
  } entry_t;

  initial begin
    entry_t fixed_entries[2];
    entry_t dyn_entries[];
    entry_t assoc_entries[int];
    entry_t wildcard_entries[*];
    entry_t queued_entries[$];
    entry_t selected[$];
    int indices[$];

    fixed_entries.sort();
    dyn_entries.rsort();
    selected = assoc_entries.min();
    selected = wildcard_entries.min();
    selected = queued_entries.max();
    selected = queued_entries.unique();
    selected = wildcard_entries.unique();
    indices = assoc_entries.unique_index();

    fixed_entries.sort() with (item.id);
    dyn_entries.rsort() with (item.id);
    selected = assoc_entries.min() with (item.id);
    selected = queued_entries.max() with (item.id);
    selected = queued_entries.unique() with (item.id);
    indices = assoc_entries.unique_index() with (item.id);
    queued_entries.reverse();

    // A user can waive the warning at an individual call site.
    /* verilator lint_off ARRAYWITH */
    queued_entries.sort();
    /* verilator lint_on ARRAYWITH */
  end

  class C;
  endclass

  initial begin
    string strings[$];
    real reals[$];
    C handles[$];
    union { int a; int b; } unions[$];
    strings.sort();
    reals.rsort();
    handles.sort();
    unions.rsort();
  end

  initial begin
    struct packed { int id; } packed_entries[$];
    int scalar_entries[$];
    packed_entries.sort();
    scalar_entries.rsort();
  end
endmodule
