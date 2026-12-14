// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  typedef struct {
    event e;
    logic [6:0] pad;
  } s_t;

  // Test: event member of an element of a fixed array of structs
  s_t sa[3:1];
  int sa_idx = 2;
  int sa_wakes = 0;
  initial forever begin
    @(sa[sa_idx].e);
    ++sa_wakes;
  end
  initial begin
    #1;
    ->sa[2].e;
    #1;
    ->sa[3].e;  // Not awaited
    #1;
    `checkd(sa_wakes, 1);
  end

  // Test: event member of a plain (anonymous) struct
  struct {
    event ev;
    int pad;
  } ps;
  int ps_wakes = 0;
  initial forever begin
    @(ps.ev);
    ++ps_wakes;
  end
  initial begin
    #1;
    ->ps.ev;
    #2;
    `checkd(ps_wakes, 1);
  end

  // Test: event member of a queue element
  s_t sq[$];
  int sq_wakes = 0;
  initial begin
    s_t elem;
    sq.push_back(elem);
    sq.push_back(elem);
    fork
      begin
        @(sq[1].e);
        ++sq_wakes;
      end
    join_none
    #1;
    ->sq[1].e;
    #2;
    `checkd(sq_wakes, 1);
  end

  // Test: event array member and nested struct member
  typedef struct {
    event ea[1:2];
    s_t inner;
  } n_t;
  n_t n;
  int ea_wakes = 0;
  int inner_wakes = 0;
  initial forever begin
    @(n.ea[2]);
    ++ea_wakes;
  end
  initial forever begin
    @(n.inner.e);
    ++inner_wakes;
  end
  initial begin
    #1;
    ->n.ea[2];
    ->n.inner.e;
    #1;
    ->n.ea[1];  // Not awaited
    #1;
    `checkd(ea_wakes, 1);
    `checkd(inner_wakes, 1);
  end

  // Test: a struct copy shares its event, and comparisons compare it as a handle
  s_t c1;
  s_t c2;
  s_t c3;
  int c_wakes = 0;
  initial begin
    c2 = c1;
    fork
      begin
        @(c2.e);
        ++c_wakes;
      end
    join_none
    #1;
    ->c1.e;
    #1;
    `checkd(c_wakes, 1);
    `checkd(c1 == c2, 1'b1);
    `checkd(c1 == c3, 1'b0);
  end

  initial begin
    #4;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
