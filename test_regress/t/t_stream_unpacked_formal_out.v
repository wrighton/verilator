// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A stream argument of an output or inout formal of an unpacked type is assigned the formal's bits
// on return, and an inout one gives the formal its bits before the call (IEEE 1800-2023 13.5,
// 11.4.14)
module t;
  typedef struct {
    byte unsigned a;
    byte unsigned b;
  } st;
  typedef byte unsigned arr_t[2];
  bit [15:0] p;
  byte unsigned q[2];

  task automatic out_st(output st v);
    v = '{8'h12, 8'h34};
  endtask
  task automatic inout_st(inout st v);
    v.a = v.a + 8'h1;
    v.b = v.b + 8'h1;
  endtask
  task automatic out_arr(output arr_t v);
    v = '{8'h12, 8'h34};
  endtask
  task automatic inout_arr(inout arr_t v);
    v[0] = v[0] + 8'h1;
    v[1] = v[1] + 8'h1;
  endtask

  initial begin
    out_st({>>{p}});
    `checkh(p, 16'h1234);
    out_st({>>{q}});
    `checkh(q[0], 8'h12);
    `checkh(q[1], 8'h34);
    p = 16'h1133;
    inout_st({>>{p}});
    `checkh(p, 16'h1234);
    q = '{8'h11, 8'h33};
    inout_st({>>{q}});
    `checkh(q[0], 8'h12);
    `checkh(q[1], 8'h34);
    p = 16'h0;
    out_arr({>>{p}});
    `checkh(p, 16'h1234);
    q = '{8'h0, 8'h0};
    out_arr({>>{q}});
    `checkh(q[0], 8'h12);
    `checkh(q[1], 8'h34);
    p = 16'h1133;
    inout_arr({>>{p}});
    `checkh(p, 16'h1234);
    q = '{8'h11, 8'h33};
    inout_arr({>>{q}});
    `checkh(q[0], 8'h12);
    `checkh(q[1], 8'h34);
  end

  // Elements of queues, dynamic and associative arrays are written as other variables
  initial begin
    byte unsigned eq[$];
    byte unsigned ed[];
    byte unsigned ea[int];
    byte unsigned ex;
    #1;
    eq = '{8'h0, 8'h0, 8'h0};
    out_st({>>{eq[0], eq[1]}});
    `checkh(eq[0], 8'h12);
    `checkh(eq[1], 8'h34);
    `checkh(eq[2], 8'h00);
    inout_st({>>{eq[0], eq[1]}});
    `checkh(eq[0], 8'h13);
    `checkh(eq[1], 8'h35);
    ed = new[2];
    out_st({>>{ed[0], ed[1]}});
    `checkh(ed[0], 8'h12);
    `checkh(ed[1], 8'h34);
    inout_st({<<8{ed[0], ed[1]}});
    `checkh(ed[0], 8'h13);
    `checkh(ed[1], 8'h35);
    out_st({>>{ea[5], ea[7]}});
    `checkh(ea[5], 8'h12);
    `checkh(ea[7], 8'h34);
    inout_arr({>>{ea[5], ea[7]}});
    `checkh(ea[5], 8'h13);
    `checkh(ea[7], 8'h35);
    ex = 8'h0;
    out_arr({>>{eq[2], ex}});
    `checkh(eq[2], 8'h12);
    `checkh(ex, 8'h34);
  end

  // A narrower stream gives an inout formal its bits left-aligned, and takes the leftmost bits of
  // the formal on return
  initial begin
    byte unsigned b8;
    #1;
    b8 = 8'h12;
    inout_st({>>{b8}});
    `checkh(b8, 8'h13);
  end

  // A selected operand of the stream is evaluated once, for the call and the copy back
  byte unsigned rows[2][2];
  int row;
  int rowCalls;
  function automatic int rowIdx();
    ++rowCalls;
    return row;
  endfunction
  initial begin
    #1;
    row = 1;
    out_st({<<8{rows[rowIdx()]}});
    `checkh(rows[1][0], 8'h34);
    `checkh(rows[1][1], 8'h12);
    `checkh(rowCalls, 1);
    row = 0;
    rows[0] = '{8'h10, 8'h20};
    inout_st({>>{rows[rowIdx()]}});
    `checkh(rows[0][0], 8'h11);
    `checkh(rows[0][1], 8'h21);
    `checkh(rowCalls, 2);
    inout_st({<<8{rows[rowIdx()]}});
    `checkh(rows[0][0], 8'h12);
    `checkh(rows[0][1], 8'h22);
    `checkh(rowCalls, 3);
    row = 1;
    out_arr({>>{rows[rowIdx()]}});
    `checkh(rows[1][0], 8'h12);
    `checkh(rows[1][1], 8'h34);
    `checkh(rowCalls, 4);
    inout_arr({<<4{rows[rowIdx()]}});
    `checkh(rows[1][0], 8'h22);
    `checkh(rows[1][1], 8'h44);
    `checkh(rowCalls, 5);
  end

  // A stream argument of an input queue or dynamic array formal is its value, of all of the
  // stream's bits, as in an assignment
  function automatic int in_queue(input bit [7:0] v[$]);
    return v.size() * 16 + int'(v[v.size()-1]);
  endfunction
  function automatic int in_dynamic(input bit [7:0] v[]);
    return v.size() * 16 + int'(v[v.size()-1]);
  endfunction
  initial begin
    bit [7:0] iq[$];
    byte unsigned ic;
    iq = '{8'h01, 8'h02};
    ic = 8'h03;
    `checkh(in_queue({>>{iq}}), 34);
    `checkh(in_queue({<<8{iq}}), 33);
    `checkh(in_queue({>>{iq, ic}}), 51);
    `checkh(in_dynamic({>>{iq}}), 34);
    `checkh(in_dynamic({<<8{iq}}), 33);
    `checkh(in_dynamic({>>{iq, ic}}), 51);
  end

  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
