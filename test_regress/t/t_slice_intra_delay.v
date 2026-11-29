// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

module t;
  typedef int pair_t[2];
  typedef struct {
    int x;
    int y;
  } xy_t;

  initial begin
    // Test: an intra-assignment delay of a whole unpacked array or struct assignment is waited
    // for once, after which all elements are written together
    pair_t src;
    pair_t ndst;
    pair_t dq[$];
    xy_t sq[$];
    int quad[4];
    int a, b, c, d, e, f;
    src = '{9, 10};
    dq.push_back('{1, 2});
    dq.push_back('{3, 4});
    sq.push_back('{5, 6});
    quad = '{default: 0};
    #100;
    fork
      begin
        pair_t'{a, b} = #3 dq.pop_front();
        `checkd($time, 103);
        xy_t'{y: c, x: d} = #3 sq.pop_front();
        `checkd($time, 106);
        pair_t'{e, f} = #3 src;
        `checkd($time, 109);
        ndst <= #3 dq.pop_front();
        `checkd($time, 109);
        quad[1:2] = #5 src;
        `checkd($time, 114);
      end
      begin
        #2;
        `checkd(a, 0);
        #2;
        `checkd(a, 1);
        `checkd(b, 2);
        `checkd(dq.size(), 1);
        #1;
        `checkd(c, 0);
        #2;
        `checkd(d, 5);
        `checkd(c, 6);
        `checkd(sq.size(), 0);
        `checkd(e, 0);
        #1;
        `checkd(e, 0);
        #2;
        `checkd(e, 9);
        `checkd(f, 10);
        `checkd(dq.size(), 0);
        `checkp(ndst, "'{'h0, 'h0}");
        #3;
        `checkp(ndst, "'{'h3, 'h4}");
        `checkp(quad, "'{'h0, 'h0, 'h0, 'h0}");
        #2;
        `checkp(quad, "'{'h0, 'h9, 'ha, 'h0}");
      end
    join
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
