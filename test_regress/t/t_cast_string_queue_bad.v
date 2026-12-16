// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A string casts only to a queue or dynamic array of a bit-stream type (IEEE 1800-2023 6.24.3)
module t;
  class Cls;
  endclass
  typedef union {
    int i;
    int j;
  } uni_t;
  typedef int assoc_t[int];
  typedef real reals_t[$];
  typedef chandle chandles_t[];
  typedef event events_t[$];
  typedef Cls objs_t[];
  typedef uni_t unis_t[$];
  typedef assoc_t assocs_t[];

  initial begin
    automatic string s = "cd";
    automatic reals_t reals = reals_t'(s);
    automatic chandles_t chandles = chandles_t'(s);
    automatic events_t events = events_t'(s);
    automatic objs_t objs = objs_t'(s);
    automatic unis_t unis = unis_t'(s);
    automatic assocs_t assocs = assocs_t'(s);
  end
endmodule
