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

  int calls = 0;
  int idx_calls = 0;

  function automatic pair_t next_pair();
    ++calls;
    return '{calls * 10, calls * 10 + 1};
  endfunction
  function automatic int next_idx(int i);
    ++idx_calls;
    return i;
  endfunction

  initial begin
    // Test: an impure side of a whole unpacked array assignment is evaluated once
    pair_t p;
    pair_t pq[$];
    pair_t pa[int];
    pair_t pw[*];
    pair_t arr[3];
    int quad[4];
    for (int i = 0; i < 4; ++i) begin
      pq.push_back('{i, i + 1});
      // Writes to an associative array or queue element create it
      pa[i] = '{i + 2, i + 3};
      pw[i] = pq[i];
      pq[i] = '{i + 4, i + 5};
    end
    `checkp(pa, "'{'h0:'{'h2, 'h3}, 'h1:'{'h3, 'h4}, 'h2:'{'h4, 'h5}, 'h3:'{'h5, 'h6}}");
    `checkp(pw[3], "'{'h3, 'h4}");
    `checkp(pq, "'{'{'h4, 'h5}, '{'h5, 'h6}, '{'h6, 'h7}, '{'h7, 'h8}}");
    // A popped element is read once
    p = pq.pop_front();
    `checkp(p, "'{'h4, 'h5}");
    `checkd(pq.size(), 3);
    p = pq.pop_back();
    `checkp(p, "'{'h7, 'h8}");
    `checkd(pq.size(), 2);
    quad = '{default: 0};
    quad[1:2] = pq.pop_front();
    `checkp(quad, "'{'h0, 'h5, 'h6, 'h0}");
    `checkd(pq.size(), 1);
    // An impure source of an assignment pattern target is read once
    begin
      int a, b;
      pq.push_back('{9, 10});
      pq.push_back('{11, 12});
      pair_t'{a, b} = pq.pop_front();
      `checkd(a, 6);
      `checkd(b, 7);
      `checkd(pq.size(), 2);
      pair_t'{b, a} = pq.pop_back();
      `checkd(a, 12);
      `checkd(b, 11);
      `checkd(pq.size(), 1);
    end
    // A function result is read once
    arr[0] = next_pair();
    `checkp(arr[0], "'{'ha, 'hb}");
    `checkd(calls, 1);
    // An impure index is evaluated once
    arr[next_idx(2)] = '{7, 8};
    `checkp(arr[2], "'{'h7, 'h8}");
    `checkd(idx_calls, 1);
  end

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
    int a, b, c, d, e, f;
    src = '{9, 10};
    dq.push_back('{1, 2});
    dq.push_back('{3, 4});
    sq.push_back('{5, 6});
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
      end
    join
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
