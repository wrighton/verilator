// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define STRINGIFY(x) `"x`"

module t;
  // Not used otherwise, so tracing must not need the C++ comparison of its events
  union {
    event e;
    int i;
  } unused;

  // Likewise the types of the members
  typedef struct {
    event e;
    int i;
  } struct_t;
  typedef union {
    event e[2];
    int i;
  } union_t;
  union {
    struct_t s;
    int i;
  } unused_struct;
  union {
    union_t u;
    int i;
  } unused_union;

  int cyc = 0;

  initial begin
    $dumpfile({`STRINGIFY(`TEST_OBJ_DIR), "/simx.vcd"});
    $dumpvars;
    #1;
    cyc = 1;
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
