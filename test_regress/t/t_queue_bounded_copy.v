// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A copy of a queue in a bounded queue keeps no more elements than its bound allows
// (IEEE 1800-2023 7.10.5)

module t (
    output int held_short_size,
    output int held_long_size
);
  int src[$];
  int short_q[$:1];
  int long_q[$:3];
  int comb_q[$:1];
  int same_q[$:1];
  int wide_q[$];
  assign short_q = src;
  assign long_q = src;
  always_comb comb_q = src;
  assign same_q = short_q;
  assign wide_q = short_q;
  int short_size, long_size;
  assign short_size = short_q.size();
  assign long_size = long_q.size();
  initial begin
    src = '{10, 11, 12, 13, 14};
    #1;
    `checkd(short_size, 2);
    `checkd(long_size, 4);
    `checkd(short_q.size(), 2);
    `checkd(comb_q.size(), 2);
    `checkd(same_q.size(), 2);
    `checkd(wide_q.size(), 2);
    `checkd(long_q[3], 13);
    src.push_back(15);
    src[0] = 30;
    #1;
    `checkd(short_size, 2);
    `checkd(short_q[0], 30);
    `checkd(long_size, 4);
  end

  // Other sources and typedefs: a fixed-size or dynamic array, a typedef of the bounded queue
  typedef int bounded1_t[$:1];
  typedef int unbounded_q_t[$];
  int fsrc[5];
  int fdst[$:2];
  assign fdst = fsrc;
  int dynsrc[];
  int dyndst[$:1];
  assign dyndst = dynsrc;
  unbounded_q_t tdsrc;
  bounded1_t tddst;
  assign tddst = tdsrc;
  int bsrc[$:3];
  int bdst[$:1];
  assign bdst = bsrc;
  int fdst_size, dyndst_size, tddst_size, bdst_size;
  assign bdst_size = bdst.size();
  assign fdst_size = fdst.size();
  assign dyndst_size = dyndst.size();
  assign tddst_size = tddst.size();
  initial begin
    fsrc = '{1, 2, 3, 4, 5};
    dynsrc = '{1, 2, 3};
    tdsrc = '{1, 2, 3};
    bsrc = '{1, 2, 3};
    #1;
    `checkd(bdst_size, 2);
    `checkd(fdst_size, 3);
    `checkd(fdst[2], 3);
    `checkd(dyndst_size, 2);
    `checkd(tddst_size, 2);
  end

  // Copies of different bounds, each with an element passed to a reference argument
  int hsrc[$];
  int held_short[$:1];
  int held_long[$:3];
  assign held_short = hsrc;
  assign held_long = hsrc;
  assign held_short_size = held_short.size();
  assign held_long_size = held_long.size();
  task automatic observe(const ref int v, output int last);
    #9;
    last = v;
  endtask
  int held_a, held_b;
  initial begin
    hsrc = '{0, 31, 12};
    #2;
    fork
      observe(held_short[1], held_a);
      observe(held_long[1], held_b);
    join_none
    #5;
    hsrc.push_back(99);
    hsrc[1] = 54;
    #12;
    `checkd(held_short_size, 2);
    `checkd(held_long_size, 4);
    `checkd(held_a, 31);
    `checkd(held_b, 31);
  end

  // Containers of queues copied to containers of bounded queues, and back
  typedef int unbounded_t[$];
  typedef int bounded_t[$:1];
  int csrc[][$];
  int cdst[][$:1];
  assign cdst = csrc;
  int cdst_size;
  assign cdst_size = cdst[1].size();
  unbounded_t nsrc[$:1];
  bounded_t ndst[$:1];
  assign ndst = nsrc;
  int ndst_size;
  assign ndst_size = ndst[1].size();
  int asrc[int][$];
  int adst[int][$:1];
  assign adst = asrc;
  int wsrc[*] [$];
  int wdst[*] [$:1];
  assign wdst = wsrc;
  int usrc[$][$];
  int udst[$][$:1];
  assign udst = usrc;
  int adst_size, wdst_size, udst_size;
  assign adst_size = adst[3].size();
  assign wdst_size = wdst["k"].size();
  assign udst_size = udst[0].size();
  int rsrc[int][$:1];
  int rdst[int][$];
  int rother[int][$];
  assign rdst = rsrc;
  bit requal;
  assign requal = rdst == rother;
  initial begin
    csrc = new[2];
    csrc[1] = '{1, 2, 3};
    nsrc.push_back('{4});
    nsrc.push_back('{5, 6, 7});
    asrc[3] = '{1, 2, 3};
    wsrc["k"] = '{1, 2, 3};
    usrc.push_back('{1, 2, 3});
    rsrc[2] = '{8, 9};
    rother[2] = '{8, 9};
    #1;
    `checkd(cdst_size, 2);
    `checkd(ndst_size, 2);
    `checkd(ndst[1][1], 6);
    `checkd(requal, 1'b1);
    `checkd(adst_size, 2);
    `checkd(wdst_size, 2);
    `checkd(udst_size, 2);
  end

  // A member of a struct, typed by a typedef
  typedef int unbounded2_q_t[$][$];
  typedef struct {unbounded2_q_t qq;} qq_s_t;
  qq_s_t stsrc;
  int stdst[$][$:1];
  assign stdst = stsrc.qq;
  int stdst_size;
  assign stdst_size = stdst[0].size();
  // Queues of the largest and smallest bounds
  int maxsrc[$];
  int maxdst[$:2147483647];
  int minsrc[$];
  int mindst[$:0];
  int bigdst[$:32'h8000_0000];
  assign maxdst = maxsrc;
  assign mindst = minsrc;
  assign bigdst = maxsrc;
  int maxdst_size, mindst_size, bigdst_size;
  assign maxdst_size = maxdst.size();
  assign mindst_size = mindst.size();
  assign bigdst_size = bigdst.size();
  initial begin
    stsrc.qq.push_back('{1, 2, 3});
    maxsrc = '{1, 2, 3};
    minsrc = '{1, 2, 3};
    #1;
    `checkd(stdst_size, 2);
    `checkd(maxdst_size, 3);
    `checkd(mindst_size, 1);
    `checkd(bigdst_size, 3);
  end

  // Copies that cannot drop elements, between queues of the same bound however written, or to a
  // queue of a larger bound, stay copies
  typedef int int_t;
  int_t tsrc[$:1];
  int_t tdst[$:1];
  assign tdst = tsrc;
  int ssrc[$:1'b1];
  int sdst[$:1];
  assign sdst = ssrc;
  int lsrc[$:1];
  int ldst[$:3];
  assign ldst = lsrc;
  initial begin
    tsrc = '{1, 2};
    ssrc = '{3, 4};
    lsrc = '{5, 6};
    #1;
    `checkd(ldst[1], 6);
    `checkd(tdst[1], 2);
    `checkd(sdst[1], 4);
  end

  initial begin
    #40;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
