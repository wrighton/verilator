// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  typedef struct {
    bit [6:0] tag;
    event e;
  } ev_t;

  typedef struct {
    bit [32:0] data;
    ev_t inner;
  } nest_t;

  class Cls;
    ev_t arr[2:0];
  endclass

  // Test: wait on and test triggered of an event in a struct array element
  ev_t a[3:1];
  initial begin
    int hits;
    hits = 0;
    for (int idx = 1; idx <= 3; ++idx) begin
      fork
        begin
          @(a[idx].e);
          hits += idx;
        end
        #1 ->a[idx].e;
      join
      `checkd(a[idx].e.triggered, 1'b1)
      `checkd(a[idx%3+1].e.triggered, 1'b0)
    end
    `checkd(hits, 6)
  end

  // Test: event in a struct nested in a struct array element
  nest_t n[0:4];
  initial begin
    int hits;
    hits = 0;
    for (int idx = 4; idx >= 0; idx -= 2) begin
      n[idx].data = 33'h1_0000_0000 | 33'(idx);
      fork
        begin
          @(n[idx].inner.e);
          ++hits;
        end
        #1 ->n[idx].inner.e;
      join
      `checkd(n[idx].inner.e.triggered, 1'b1)
      `checkh(n[idx].data, 33'h1_0000_0000 | 33'(idx))
    end
    `checkd(hits, 3)
  end

  // Test: dynamic, queue and associative arrays of the struct, and a class member
  initial begin
    ev_t d[];
    ev_t q[$];
    ev_t m[int];
    Cls c;
    int idx;
    c = new;
    idx = 1;
    d = new[3];
    q = d;
    m[-idx] = d[0];
    #2;
    ->d[idx].e;
    ->q[idx+1].e;
    ->m[-idx].e;
    ->c.arr[idx].e;
    `checkd(d[idx].e.triggered, 1'b1)
    `checkd(q[idx+1].e.triggered, 1'b1)
    `checkd(m[-idx].e.triggered, 1'b1)
    `checkd(c.arr[idx].e.triggered, 1'b1)
    `checkd(c.arr[idx-1].e.triggered, 1'b0)
  end

  // Test: aggregate equality compares event handles, which copying shares
  ev_t b[2];
  initial begin
    ev_t cp;
    int key[ev_t];
    int hit;
    int i;
    int j;
    hit = 0;
    i = 0;
    j = 1;
    `checkd(b[i] == b[i], 1'b1)
    `checkd(b[i] == b[j], 1'b0)
    `checkd(b[i] != b[j], 1'b1)
    cp = b[j];
    `checkd(cp == b[j], 1'b1)
    key[b[i]] = 15;
    key[b[j]] = 31;
    `checkd(key.num(), 2)
    `checkd(key[cp], 31)
    fork
      begin
        @(cp.e);
        hit = 1;
      end
      #3 ->b[j].e;
    join
    `checkd(hit, 1)
  end

  initial begin
    #20;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
