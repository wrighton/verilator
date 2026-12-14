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

// Queues, dynamic arrays, queues of wide values, and associative arrays with wide keys or values,
// of a module and as static members of a class, set before a save, survive the save and restore
// (--savable)
class Store;
  static int q[$];
  static int d[];
  static logic [94:0] wq[$];
  static int wk[bit [94:0]];
  static logic [94:0] wv[int];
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

  task automatic check(int qv[$], int dv[], logic [94:0] wqv[$], int wkv[bit [94:0]],
                       logic [94:0] wvv[int], int base);
    `checkd(qv.size(), 3);
    `checkd(qv[0], base + 1);
    `checkd(qv[2], base + 3);
    `checkd(dv.size(), 2);
    `checkd(dv[1], base + 5);
    `checkd(wqv.size(), 2);
    `checkh(wqv[1], {base[30:0], 64'h1234_5678_9abc_def1});
    `checkd(wkv.size(), 2);
    `checkd(wkv[{base[30:0], 64'h1}], base + 7);
    `checkd(wkv[{31'h0, 64'h2}], base + 8);
    `checkd(wvv.size(), 1);
    `checkh(wvv[base], {base[30:0], 64'hfedc_ba98_7654_3211});
  endtask

  task automatic fill(ref int qv[$], ref int dv[], ref logic [94:0] wqv[$], ref int wkv[bit [94:0]],
                      ref logic [94:0] wvv[int], input int base);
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
  endtask

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if ($test$plusargs("save_restore") != 0 && !restored) begin
      restored = 1;
      check(q, d, wq, wk, wv, 'h10);
      check(Store::q, Store::d, Store::wq, Store::wk, Store::wv, 'h20);
    end
    if (cyc == 0) begin
      fill(q, d, wq, wk, wv, 'h10);
      fill(Store::q, Store::d, Store::wq, Store::wk, Store::wv, 'h20);
    end
    else if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        `stop;
      end
    end
    else if (cyc == 70) begin
      fill(q, d, wq, wk, wv, 'h30);
      fill(Store::q, Store::d, Store::wq, Store::wk, Store::wv, 'h40);
    end
    else if (cyc == 99) begin
      check(q, d, wq, wk, wv, 'h30);
      check(Store::q, Store::d, Store::wq, Store::wk, Store::wv, 'h40);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
