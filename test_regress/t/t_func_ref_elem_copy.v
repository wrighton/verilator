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

// An element of a queue, dynamic or associative array in a copy made by a continuous
// assignment, passed to a reference argument, stays the element of the copy, which the next
// copy replaces (IEEE 1800-2023 7.6, 13.5.2), so a later write of the source is not seen

task automatic watch(const ref int e, output int last);
  #10;
  last = e;
endtask

task automatic watch33(const ref logic [32:0] e, output logic [32:0] last);
  #10;
  last = e;
endtask

typedef struct {int q[$];} sq_t;

module t (
    output int wide_2,
    output int short_1
);
  // Elements of continuous assignment copies
  int src_q[$];
  int src_d[];
  int src_fq[2][$];
  int src_rq[3:1][$];
  int src_a[int];
  sq_t src_s;
  logic [32:0] src_w[$];
  int cq[$];
  int cd[];
  int cfq[2][$];
  int crq[3:1][$];
  int ca[int];
  sq_t cs;
  logic [32:0] cw[$];
  int bq[$];
  int bd[];
  int k1[$];
  int k2[$];
  bit sel = 1'b1;
  int tq[$];
  int tq_other[$] = '{21, 41};
  assign cq = src_q;
  assign cd = src_d;
  assign cfq = src_fq;
  assign crq = src_rq;
  assign ca = src_a;
  assign cs = src_s;
  assign cw = src_w;
  always_comb bq = src_q;
  always_comb bd = src_d;
  assign k1 = src_q;
  assign k2 = k1;
  assign tq = sel ? src_q : tq_other;
  int clast[10];
  initial begin
    #1;
    watch(cq[1], clast[0]);
  end
  initial begin
    #1;
    watch(cd[1], clast[1]);
  end
  initial begin
    #1;
    watch(cfq[1][1], clast[2]);
  end
  initial begin
    #1;
    watch(cs.q[1], clast[3]);
  end
  initial begin
    #1;
    watch(bq[1], clast[4]);
  end
  initial begin
    #1;
    watch(bd[1], clast[5]);
  end
  initial begin
    #1;
    watch(k2[1], clast[6]);
  end
  initial begin
    #1;
    watch(tq[1], clast[7]);
  end
  initial begin
    #1;
    watch(crq[3][1], clast[8]);
  end
  initial begin
    #1;
    watch(ca[-5], clast[9]);
  end
  logic [32:0] wlast;
  initial begin
    #1;
    watch33(cw[1], wlast);
  end
  // An element of a copy not passed to a reference argument reads the source's current value
  int uq[$];
  int ulast;
  assign uq = src_q;
  always_comb ulast = uq[1];
  initial begin
    src_q = '{11, 31};
    src_d = '{11, 31};
    src_fq[1] = '{11, 31};
    src_rq[3] = '{11, 31};
    src_a[-5] = 31;
    src_s.q = '{11, 31};
    src_w = '{33'h0_0000_0011, 33'h1_0000_0031};
    #5;
    src_q[1] = 54;
    src_d[1] = 54;
    src_fq[1][1] = 54;
    src_rq[3][1] = 54;
    src_a[-5] = 54;
    src_s.q[1] = 54;
    src_w[1] = 33'h1_0000_0054;
    #10;
    foreach (clast[i]) `checkd(clast[i], 31);
    `checkh(wlast, 33'h1_0000_0031);
    // The other arm of the condition
    sel = 1'b0;
    #1;
    `checkd(tq[1], 41);
    `checkd(ulast, 54);
  end

  // Copies of one queue in an unbounded and a bounded queue, each read and with an element bound
  int dsrc[$];
  int dwide[$];
  int dshort[$:1];
  assign dwide = dsrc;
  assign dshort = dsrc;
  assign wide_2 = dwide.size() > 2 ? dwide[2] : -1;
  assign short_1 = dshort.size() > 1 ? dshort[1] : -1;
  int dlast[2];
  initial begin
    dsrc = '{11, 31, 41};
    #1;
    fork
      watch(dwide[2], dlast[0]);
      watch(dshort[1], dlast[1]);
    join_none
    #2;
    dsrc = '{12, 54, 64};
    #12;
    `checkd(dlast[0], 41);
    `checkd(dlast[1], 31);
    `checkd(wide_2, 64);
    `checkd(short_1, 54);
  end

  initial begin
    #20;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
