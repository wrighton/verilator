// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Queues, dynamic arrays, queues of wide values or fixed arrays, associative arrays of queues,
// and associative arrays with wide keys or values, of a module and as static members of a class,
// set before a save, survive the save and restore (--savable)
typedef int row_t[3:1];
typedef int queue_t[$];
typedef string names_t[$];
typedef logic [31:0] lqueue_t[$];
typedef struct {
  int a;
  logic [94:0] w;
} pair_t;
typedef struct packed {
  logic [7:0] tag;
  logic [94:0] w;
} packed_t;
class Store;
  static int q[$];
  static int d[];
  static logic [94:0] wq[$];
  static int wk[bit [94:0]];
  static logic [94:0] wv[int];
  static row_t rq[$];
  static queue_t aq[int];
  Store next;  // A class handle not static, not saved
endclass

module t (
    input clk
);
  integer cyc = 0;
  bit restored = 0;
  int q[$];
  int d[];
  logic [94:0] wq[$];
  int wk[bit [94:0]];
  logic [94:0] wv[int];
  row_t rq[$];
  queue_t aq[int];

  // Strings, reals, a typedef, bounded queues and an empty one
  names_t sq;
  real rd[];
  int bq[$:2];
  int zq[$:0];
  int eq[$];
  // A queue's default, copied from another, all random (+verilator+rand+reset+2)
  logic [31:0] dq1[$];
  logic [31:0] dq2[$];
  logic [31:0] dflt;
  // An associative array of queues, one assigned a queue with another default, all random
  lqueue_t a1[int];
  lqueue_t a2;
  logic [31:0] adflt;
  // An unpacked structure set from a constant one, which Verilator keeps whole
  localparam pair_t PAIR = '{3, 95'h4};
  pair_t pr;
  // A queue of packed structures
  packed_t pkq[$];

  task automatic check(int qv[$], int dv[], logic [94:0] wqv[$], int wkv[bit [94:0]],
                       logic [94:0] wvv[int], row_t rqv[$], queue_t aqv[int], int base);
    `checkd(qv.size(), 3);
    `checkd(qv[0], base + 1);
    `checkd(qv[1], base + 2);
    `checkd(qv[2], base + 3);
    `checkd(dv.size(), 2);
    `checkd(dv[0], base + 4);
    `checkd(dv[1], base + 5);
    `checkd(wqv.size(), 2);
    `checkh(wqv[0], {base[30:0], 64'h0});
    `checkh(wqv[1], {base[30:0], 64'h1234_5678_9abc_def1});
    `checkd(wkv.size(), 2);
    `checkd(wkv[{base[30:0], 64'h1}], base + 7);
    `checkd(wkv[{31'h0, 64'h2}], base + 8);
    `checkd(wvv.size(), 1);
    `checkh(wvv[base], {base[30:0], 64'hfedc_ba98_7654_3211});
    `checkd(rqv.size(), 2);
    `checkd(rqv[0][3], base + 9);
    `checkd(rqv[0][2], base + 10);
    `checkd(rqv[0][1], base + 11);
    `checkd(rqv[1][3], base + 12);
    `checkd(rqv[1][2], base + 13);
    `checkd(rqv[1][1], base + 14);
    `checkd(aqv.size(), 2);
    `checkd(aqv[base].size(), 2);
    `checkd(aqv[base][0], base + 15);
    `checkd(aqv[base][1], base + 16);
    `checkd(aqv[base+1].size(), 0);
  endtask

  task automatic fill(ref int qv[$], ref int dv[], ref logic [94:0] wqv[$], ref int wkv[bit [94:0]],
                      ref logic [94:0] wvv[int], ref row_t rqv[$], ref queue_t aqv[int],
                      input int base);
    qv = '{base + 1, base + 2, base + 3};
    dv = new[2];
    dv[0] = base + 4;
    dv[1] = base + 5;
    wqv = '{{base[30:0], 64'h0}, {base[30:0], 64'h1234_5678_9abc_def1}};
    wkv.delete();
    wkv[{base[30:0], 64'h1}] = base + 7;
    wkv[{31'h0, 64'h2}] = base + 8;
    wvv.delete();
    wvv[base] = {base[30:0], 64'hfedc_ba98_7654_3211};
    rqv = '{'{base + 9, base + 10, base + 11}, '{base + 12, base + 13, base + 14}};
    aqv.delete();
    aqv[base] = '{base + 15, base + 16};
    aqv[base+1] = '{};
  endtask

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if ($test$plusargs("save_restore") != 0 && !restored) begin
      restored = 1;
      `checkd(sq.size(), 2);
      `checks(sq[0], "first");
      `checks(sq[1], "a string longer than any small-string buffer");
      `checkd(rd.size(), 2);
      `checkr(rd[0], 1.25);
      `checkr(rd[1], -2.5);
      `checkd(bq.size(), 3);
      `checkd(bq[0], 21);
      `checkd(bq[1], 22);
      `checkd(bq[2], 23);
      `checkd(zq.size(), 1);
      `checkd(zq[0], 24);
      `checkd(eq.size(), 0);
      `checkh(dq1[100], dflt);
      `checkd(a1.size(), 1);
      `checkd(a1[3].size(), 0);
      `checkh(a1[3][50], adflt);
      `checkd(pr.a, 3);
      `checkh(pr.w, 95'h4);
      `checkd(pkq.size(), 2);
      `checkh(pkq[0], {8'ha5, 31'h1, 64'h2});
      `checkh(pkq[1], {8'h5a, 31'h7fff_ffff, 64'hfedc_ba98_7654_3210});
      check(q, d, wq, wk, wv, rq, aq, 'h10);
      check(Store::q, Store::d, Store::wq, Store::wk, Store::wv, Store::rq, Store::aq, 'h20);
    end
    if (cyc == 0) begin
      sq = '{"first", "a string longer than any small-string buffer"};
      rd = new[2];
      rd[0] = 1.25;
      rd[1] = -2.5;
      bq = '{21, 22, 23};
      zq = '{24};
      eq = '{};
      dq1 = dq2;
      dflt = dq1[100];
      // The entry's default differs from the queue's, so only the queue's restored shows
      `checkh(a1[3][50] !== a2[50], 1'b1);
      a1[3] = a2;
      adflt = a2[50];
      `checkh(a1[3][50], adflt);
      pr = PAIR;
      pkq.push_back('{tag: 8'ha5, w: {31'h1, 64'h2}});
      pkq.push_back('{tag: 8'h5a, w: {31'h7fff_ffff, 64'hfedc_ba98_7654_3210}});
      fill(q, d, wq, wk, wv, rq, aq, 'h10);
      fill(Store::q, Store::d, Store::wq, Store::wk, Store::wv, Store::rq, Store::aq, 'h20);
    end
    else if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        `stop;
      end
    end
    else if (cyc == 70) begin
      fill(q, d, wq, wk, wv, rq, aq, 'h30);
      fill(Store::q, Store::d, Store::wq, Store::wk, Store::wv, Store::rq, Store::aq, 'h40);
    end
    else if (cyc == 99) begin
      check(q, d, wq, wk, wv, rq, aq, 'h30);
      check(Store::q, Store::d, Store::wq, Store::wk, Store::wv, Store::rq, Store::aq, 'h40);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
