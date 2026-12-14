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
  // Queues of large bounds, up to one no queue can reach
  int maxsrc[$];
  int maxdst[$:2147483647];
  int bigdst[$:64'h1_0000_0000];
  int hugedst[$:64'h8000_0000_0000_0000];
  int widedst[$:65'h1_0000_0000_0000_0000];
  assign maxdst = maxsrc;
  assign bigdst = maxsrc;
  assign hugedst = maxsrc;
  assign widedst = maxsrc;
  int maxdst_size, bigdst_size, hugedst_size, widedst_size;
  assign maxdst_size = maxdst.size();
  assign bigdst_size = bigdst.size();
  assign hugedst_size = hugedst.size();
  assign widedst_size = widedst.size();
  initial begin
    stsrc.qq.push_back('{1, 2, 3});
    maxsrc = '{1, 2, 3};
    #1;
    `checkd(stdst_size, 2);
    `checkd(maxdst_size, 3);
    `checkd(bigdst_size, 3);
    `checkd(hugedst_size, 3);
    `checkd(widedst_size, 3);
  end

  // Unbounded queues of a fixed-size array copied to bounded ones of a dynamic array
  typedef int bounded3_t[$:1];
  typedef int unbounded3_t[$];
  unbounded3_t fqsrc[2];
  bounded3_t fqdst[];
  assign fqdst = fqsrc;
  int fqdst_size0, fqdst_size1;
  assign fqdst_size0 = fqdst[0].size();
  assign fqdst_size1 = fqdst[1].size();
  initial begin
    fqsrc[0] = '{1, 2, 3};
    fqsrc[1] = '{1, 2, 3, 4};
    #1;
    `checkd(fqdst_size0, 2);
    `checkd(fqdst_size1, 2);
  end

  // A conditional of queues differing only in bounds, holding either value
  initial begin
    int wide[$];
    int narrow[$:1];
    int wq[$][$];
    int nq[$][$:1];
    bit t;
    wide = '{1, 2, 3, 4, 5};
    wq = '{'{1, 2, 3}};
    t = wide.size() == 5;
    `checkd((t ? wide : narrow) == wide, 1'b1);
    `checkd($size(t ? wide : narrow), 5);
    `checkd((t ? narrow : wide) == wide, 1'b0);
    `checkd((t ? wq : nq) == wq, 1'b1);
  end
  initial begin
    int u[$];
    int u5[$];
    int b3[$:3];
    bit sel;
    u = '{1, 2, 3, 4, 5};
    u5 = '{1, 2, 3, 4, 5};
    sel = u.size() == 5;
    `checkd((sel ? u : b3) == u5, 1'b1);
  end

  // Queues of other bounds as a by-value output argument, copied out to a bounded queue, and
  // associative arrays of them as an input argument
  task automatic qget(output int o[$]);
    // verilator no_inline_task
    o = '{1, 2, 3};
  endtask
  function automatic int asize(int a[int][$]);
    // verilator no_inline_task
    return a[3].size();
  endfunction
  initial begin
    int bq[$:1];
    int ab[int][$:1];
    qget(bq);
    `checkd(bq.size(), 2);
    ab[3] = '{1, 2};
    `checkd(asize(ab), 2);
  end

  // Wildcard associative arrays of queues as a by-value argument of other bounds
  function automatic int wsize(int a[*] [$]);
    // verilator no_inline_task
    return a[8'h3].size();
  endfunction
  initial begin
    int wb[*] [$:1];
    wb[8'h3] = '{1, 2};
    `checkd(wsize(wb), 2);
  end

  // A bounded copy in a conditional with an unbounded queue, also within queues, and as a
  // by-value argument of an unbounded queue type
  int csel_src[$];
  int csel_q[$:1];
  int csel_alt[$];
  int csel_r[$];
  bit csel;
  assign csel_q = csel_src;
  assign csel_r = csel ? csel_q : csel_alt;
  int csel_r2[$];
  assign csel_r2 = csel ? csel_alt : csel_q;
  bit csel_eq;
  assign csel_eq = (csel ? csel_q : csel_alt) == csel_alt;
  int nsel_src[$][$];
  int nsel_q[$][$:1];
  int nsel_alt[$][$];
  int nsel_r[$][$];
  assign nsel_q = nsel_src;
  assign nsel_r = csel ? nsel_q : nsel_alt;
  function automatic int qsize(unbounded3_t a);
    // verilator no_inline_task
    return a.size();
  endfunction
  int arg_size;
  assign arg_size = qsize(csel_q);
  initial begin
    csel_src = '{1, 2, 3};
    csel_alt = '{4, 5, 6, 7};
    nsel_src = '{'{1, 2, 3}};
    nsel_alt = '{'{4, 5, 6, 7}};
    csel = csel_src.size() == 3;
    #1;
    `checkd(csel_r.size(), 2);
    `checkd(csel_r2.size(), 4);
    `checkd(csel_eq, 1'b0);
    `checkd(nsel_r[0].size(), 2);
    `checkd(arg_size, 2);
    csel = csel_src.size() == 2;
    #1;
    `checkd(csel_r.size(), 4);
    `checkd(csel_r2.size(), 2);
    `checkd(csel_eq, 1'b1);
    `checkd(nsel_r[0].size(), 4);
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
