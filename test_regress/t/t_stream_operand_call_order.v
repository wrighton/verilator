// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The operands of a stream are converted left to right, each once (IEEE 1800-2023 11.4.14.1), so
// an operand before a call with a side effect is read before it, and one after it after it
module t;
  byte unsigned a;
  byte unsigned b;
  int calls;
  bit [23:0] x;
  bit [31:0] y;

  function automatic byte unsigned f();
    ++calls;
    a = 8'h22;
    return 8'h33;
  endfunction

  initial begin
    a = 8'h11;
    x = {>>{a, f(), a}};
    `checkh(x, 24'h113322);
    `checkh(calls, 1);
    a = 8'h11;
    x = {<<8{a, f(), a}};
    `checkh(x, 24'h223311);
    `checkh(calls, 2);
    a = 8'h11;
    b = 8'h44;
    y = {>>{{>>{a, f(), a}}, b}};
    `checkh(y, 32'h11332244);
    `checkh(calls, 3);
  end

  // Also in the default value of an argument, evaluated where called, and in a static initial
  // value, evaluated before running
  byte unsigned d;
  int dcalls;
  function automatic byte unsigned df();
    ++dcalls;
    d = 8'h22;
    return 8'h33;
  endfunction
  task automatic dshow(output bit [23:0] got, input bit [23:0] value = {>>{d, df(), d}});
    got = value;
  endtask
  function automatic bit [23:0] dstatic();
    static bit [23:0] value = {<<8{d, df(), d}};
    return value;
  endfunction
  initial begin
    bit [23:0] got;
    #1;
    `checkh(dstatic(), 24'h223300);
    d = 8'h11;
    dshow(got);
    `checkh(got, 24'h113322);
    `checkh(dcalls, 2);
  end

  // A stream written by each kind of writer, with operands of each shape, writes each operand
  // as unpacked in turn, its impure index evaluated once
  byte unsigned wp;
  byte unsigned wa[2];
  bit [15:0] ww;
  byte unsigned wq[$];
  byte unsigned wm[int];
  byte unsigned wd[];
  byte unsigned wb;
  bit [15:0] wc;
  int wn;
  bit wdone;
  wire [7:0] wr1, wr2, wl41, wl42, wl81, wl82;
  assign{>>{wr1, wr2}} = 16'h1e5c;
  assign{<<4{wl41, wl42}} = 16'h1e5c;
  assign{<<8{wl81, wl82}} = 16'h1e5c;
  function automatic int widx();
    ++wn;
    return 1;
  endfunction
  function automatic void wout(output bit [15:0] v);
    v = 16'h1e5c;
  endfunction
  task automatic wtout(output bit [15:0] v);
    v = 16'h1e5c;
  endtask
  task automatic wdout(output bit [15:0] v);
    #1 v = 16'h1e5c;
  endtask
  task automatic winout(inout bit [15:0] v);
    v = v ^ 16'h0ff0;
  endtask
  function automatic void wout24(output bit [23:0] v);
    v = 24'h112233;
  endfunction
  task automatic wtout24(output bit [23:0] v);
    v = 24'h112233;
  endtask
  task automatic wdout24(output bit [23:0] v);
    #1 v = 24'h112233;
  endtask
  task automatic winout24(inout bit [23:0] v);
    v = v ^ 24'h0ff00f;
  endtask
  // A stream in an index, as an argument of a function or the operand of a cast, is a value, also
  // in a target or an output or inout argument, with a dynamically sized operand, and with its
  // operands read in order
  typedef bit [1:0] x2_t;
  typedef bit [23:0] x24_t;
  byte xa[4];
  byte xb = 8'h00;
  byte xc = 8'h02;
  bit xb1 = 1'b1;
  bit xc1 = 1'b0;
  byte xdq[] = '{8'h00};
  bit [7:0] xq[$] = '{8'h01};
  byte xg;
  int xn;
  function automatic bit [1:0] xidx(input logic [15:0] v);
    return v[1:0];
  endfunction
  function automatic bit [1:0] xqidx(input bit [7:0] v[$]);
    return v.size() == 2 && v[0] == 8'h01 && v[1] == 8'h02 ? 2 : 3;
  endfunction
  function automatic byte xside();
    ++xn;
    xg = 8'h22;
    return 8'h33;
  endfunction
  function automatic bit [1:0] xorder(input logic [23:0] v);
    return v == 24'h113322 ? 1 : 2;
  endfunction
  function automatic void xout(output byte o);
    o = 8'h5a;
  endfunction
  task automatic xinout(inout byte o);
    o = o + 8'h11;
  endtask
  task automatic wreset();
    wp = 8'h73;
    wa = '{8'h00, 8'h73};
    ww = 16'h7300;
    wq = '{8'h00, 8'h73};
    wm[5] = 8'h73;
    wd = new[2];
    wd[1] = 8'h73;
    wb = 8'h96;
    wc = 16'h004d;
    wn = 0;
  endtask
  // verilog_format: off
  `define WCHECK(x, ex, eb, en) `checkh(x, ex); `checkh(wb, eb); `checkh(wn, en);
  // Each writer of a stream 's' of operands 'x' and wb gives 'ex' and 'eb', an inout argument
  // 'ix' and 'ib', with 'en' calls of the index
  `define WROW(s, x, ex, eb, ix, ib, en) \
    wreset(); s = 16'h1e5c; `WCHECK(x, ex, eb, en) \
    wreset(); s <= 16'h1e5c; #1; `WCHECK(x, ex, eb, en) \
    wreset(); s = #1 16'h1e5c; `WCHECK(x, ex, eb, en) \
    wreset(); wout(s); `WCHECK(x, ex, eb, en) \
    wreset(); wtout(s); `WCHECK(x, ex, eb, en) \
    wreset(); wdout(s); `WCHECK(x, ex, eb, en) \
    wreset(); winout(s); `WCHECK(x, ix, ib, en)
  // Not by a nonblocking assignment, which may not write an element of a dynamically sized array
  `define WROW_DYN(s, x, ex, eb, ix, ib, en) \
    wreset(); s = 16'h1e5c; `WCHECK(x, ex, eb, en) \
    wreset(); s = #1 16'h1e5c; `WCHECK(x, ex, eb, en) \
    wreset(); wout(s); `WCHECK(x, ex, eb, en) \
    wreset(); wtout(s); `WCHECK(x, ex, eb, en) \
    wreset(); wdout(s); `WCHECK(x, ex, eb, en) \
    wreset(); winout(s); `WCHECK(x, ix, ib, en)
  `define WROW_TGT(s, x, ex, eb, en) \
    wreset(); s = 16'h1e5c; `WCHECK(x, ex, eb, en) \
    wreset(); s = #1 16'h1e5c; `WCHECK(x, ex, eb, en)
  `define WCHECK24(ex, eb, ec, en) `checkh(wa[1], ex); `checkh(wb, eb); `checkh(wc[7:0], ec); \
    `checkh(wn, en);
  `define XROW(i) \
    xa = '{0, 0, 0, 0}; xa[i] = 8'h77; `checkh(xa[2], 8'h77); \
    xa = '{0, 0, 0, 0}; xa[i] <= 8'h66; #1; `checkh(xa[2], 8'h66); \
    xa = '{0, 0, 0, 0}; xout(xa[i]); `checkh(xa[2], 8'h5a); \
    xa = '{0, 0, 0, 0}; xinout(xa[i]); `checkh(xa[2], 8'h11);
  `define XORDER(i) \
    xg = 8'h11; xn = 0; xa = '{0, 0, 0, 0}; xa[i] = 8'h77; `checkh(xa[1], 8'h77); \
    `checkh(xn, 1); \
    xg = 8'h11; xn = 0; xa = '{0, 0, 0, 0}; xout(xa[i]); `checkh(xa[1], 8'h5a); `checkh(xn, 1); \
    xg = 8'h11; xn = 0; xa = '{0, 0, 0, 0}; xinout(xa[i]); `checkh(xa[1], 8'h11); `checkh(xn, 1);
  `define WROW24(s, ex, eb, ec, ix, ib, ic, en) \
    wreset(); s = 24'h112233; `WCHECK24(ex, eb, ec, en) \
    wreset(); s <= 24'h112233; #1; `WCHECK24(ex, eb, ec, en) \
    wreset(); s = #1 24'h112233; `WCHECK24(ex, eb, ec, en) \
    wreset(); wout24(s); `WCHECK24(ex, eb, ec, en) \
    wreset(); wtout24(s); `WCHECK24(ex, eb, ec, en) \
    wreset(); wdout24(s); `WCHECK24(ex, eb, ec, en) \
    wreset(); winout24(s); `WCHECK24(ix, ib, ic, en)
  // verilog_format: on
  initial begin
    #1;
    `WROW({>>{wp, wb}}, wp, 8'h1e, 8'h5c, 8'h7c, 8'h66, 0)
    `WROW({<<4{wp, wb}}, wp, 8'hc5, 8'he1, 8'h7c, 8'h66, 0)
    `WROW({<<8{wp, wb}}, wp, 8'h5c, 8'h1e, 8'h83, 8'h99, 0)
    `WROW({>>{wa[widx()], wb}}, wa[1], 8'h1e, 8'h5c, 8'h7c, 8'h66, 1)
    `WROW({<<4{wa[widx()], wb}}, wa[1], 8'hc5, 8'he1, 8'h7c, 8'h66, 1)
    `WROW({<<8{wa[widx()], wb}}, wa[1], 8'h5c, 8'h1e, 8'h83, 8'h99, 1)
    `WROW({>>{ww[widx()*8+:8], wb}}, ww[15:8], 8'h1e, 8'h5c, 8'h7c, 8'h66, 1)
    `WROW({<<4{ww[widx()*8+:8], wb}}, ww[15:8], 8'hc5, 8'he1, 8'h7c, 8'h66, 1)
    `WROW({<<8{ww[widx()*8+:8], wb}}, ww[15:8], 8'h5c, 8'h1e, 8'h83, 8'h99, 1)
    `WROW_TGT({>>{wq[widx()], wb}}, wq[1], 8'h1e, 8'h5c, 1)
    `WROW_TGT({<<4{wq[widx()], wb}}, wq[1], 8'hc5, 8'he1, 1)
    `WROW_TGT({<<8{wq[widx()], wb}}, wq[1], 8'h5c, 8'h1e, 1)
    `WROW_TGT({>>{wm[widx()+4], wb}}, wm[5], 8'h1e, 8'h5c, 1)
    `WROW_TGT({<<4{wm[widx()+4], wb}}, wm[5], 8'hc5, 8'he1, 1)
    `WROW_TGT({<<8{wm[widx()+4], wb}}, wm[5], 8'h5c, 8'h1e, 1)
    `WROW_DYN({>>{wd[widx()], wb}}, wd[1], 8'h1e, 8'h5c, 8'h7c, 8'h66, 1)
    `WROW_DYN({<<4{wd[widx()], wb}}, wd[1], 8'hc5, 8'he1, 8'h7c, 8'h66, 1)
    `WROW_DYN({<<8{wd[widx()], wb}}, wd[1], 8'h5c, 8'h1e, 8'h83, 8'h99, 1)
    `WROW({>>{{<<4{wa[widx()]}}, wb}}, wa[1], 8'he1, 8'h5c, 8'h83, 8'h66, 1)
    `WROW({<<4{{<<4{wa[widx()]}}, wb}}, wa[1], 8'h5c, 8'he1, 8'h83, 8'h66, 1)
    `WROW({<<8{{<<4{wa[widx()]}}, wb}}, wa[1], 8'hc5, 8'h1e, 8'h7c, 8'h99, 1)
    `WROW({>>{wb, {<<4{wa[widx()]}}}}, wa[1], 8'hc5, 8'h1e, 8'h7c, 8'h99, 1)
    `WROW({<<4{wb, {<<4{wa[widx()]}}}}, wa[1], 8'h1e, 8'hc5, 8'h7c, 8'h99, 1)
    `WROW({<<8{wb, {<<4{wa[widx()]}}}}, wa[1], 8'he1, 8'h5c, 8'h83, 8'h66, 1)
    `WROW({>>{{<<4{{<<2{wa[widx()]}}}}, wb}}, wa[1], 8'h4b, 8'h5c, 8'h7c, 8'h66, 1)
    `WROW({<<4{{<<4{{<<2{wa[widx()]}}}}, wb}}, wa[1], 8'h35, 8'he1, 8'h7c, 8'h66, 1)
    `WROW({<<8{{<<4{{<<2{wa[widx()]}}}}, wb}}, wa[1], 8'h53, 8'h1e, 8'h83, 8'h99, 1)
    `WROW24({>>{{<<8{wa[widx()], wb}}, wc[7:0]}}, 8'h22, 8'h11, 8'h33, 8'h83, 8'h99, 8'h42, 1)
    `WROW24({<<4{{<<8{wa[widx()], wb}}, wc[7:0]}}, 8'h22, 8'h33, 8'h11, 8'h7c, 8'h66, 8'hbd, 1)
    `WROW24({<<8{{<<8{wa[widx()], wb}}, wc[7:0]}}, 8'h22, 8'h33, 8'h11, 8'h83, 8'h99, 8'h42, 1)
    `WROW24({>>{wc[7:0], {<<8{wa[widx()], wb}}}}, 8'h33, 8'h22, 8'h11, 8'h7c, 8'h66, 8'h42, 1)
    `WROW24({<<4{wc[7:0], {<<8{wa[widx()], wb}}}}, 8'h11, 8'h22, 8'h33, 8'h83, 8'h99, 8'hbd, 1)
    `WROW24({<<8{wc[7:0], {<<8{wa[widx()], wb}}}}, 8'h11, 8'h22, 8'h33, 8'h7c, 8'h66, 8'h42, 1)
    `checkh(wr1, 8'h1e);
    `checkh(wr2, 8'h5c);
    `checkh(wl41, 8'hc5);
    `checkh(wl42, 8'he1);
    `checkh(wl81, 8'h5c);
    `checkh(wl82, 8'h1e);
    `XROW(xidx({>>{xb, xc}}))
    `XROW(xidx({>>{xdq, xc}}))
    `XROW(x2_t'({>>{xb1, xc1}}))
    `XROW(xqidx({>>{xq, xc}}))
    `XORDER(xorder({>>{xg, xside(), xg}}))
    `XORDER(x24_t'({>>{xg, xside(), xg}}) == 24'h113322 ? 2'd1 : 2'd2)
    wdone = 1'b1;
  end

  initial begin
    wait (wdone);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
