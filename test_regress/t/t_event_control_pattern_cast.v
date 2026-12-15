// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Typed patterns of dynamic arrays, associative arrays and unpacked structs, in event controls,
// iff guards and wait conditions
class C;
endclass

module t;
  typedef byte d_t[];
  typedef C c_t[];
  typedef int a_t[string];
  typedef int w_t [*];
  typedef struct {
    int x;
    int y;
  } s_t;
  typedef struct {
    int \has.dot ;
    int \default ;
  } es_t;
  typedef int k_t[2];
  typedef int ak_t[k_t];
  function automatic d_t d_id(d_t x);
    return x;
  endfunction
  logic clk = 0;
  d_t d, d2 = '{8'h35};
  d_t de = '{8'h1};
  c_t c;
  int f[2] = '{1, 2};
  int fd[][];
  a_t a;
  w_t wa;
  s_t s = '{0, 0};
  es_t es = '{0, 0};
  ak_t ak, ak_want = '{'{1, 2} : 7};

  bit waited_dyn = 0;
  initial begin
    wait (d == d_t'{8'hd0, 8'h35});
    waited_dyn = 1;
  end
  bit waited_dyn_keyed = 0;
  initial begin
    wait (d == d_t'{1: 8'h35, default: 8'hd0});
    waited_dyn_keyed = 1;
  end
  bit waited_dyn_splice = 0;
  initial begin
    wait (d.size() != 0 && d == d_id({8'hd0, d2}));
    waited_dyn_splice = 1;
  end
  bit waited_assoc = 0;
  initial begin
    wait (a == a_t'{"k": 5, default: 1});
    waited_assoc = 1;
  end
  bit waited_wild = 0;
  initial begin
    wait (wa == w_t'{3: 7});
    waited_wild = 1;
  end
  bit waited_escaped = 0;
  initial begin
    wait (es == es_t'{\has.dot : 1, \default : 2});
    waited_escaped = 1;
  end
  bit waited_key = 0;
  initial begin
    wait (ak.size() != 0 && ak == ak_t'{'{1, 2} : 7});
    waited_key = 1;
  end
  // An empty pattern, and a class null element, are patterns, not concatenations
  bit waited_empty = 0;
  initial begin
    wait (de == d_t'{});
    waited_empty = 1;
  end
  bit waited_null = 0;
  initial begin
    wait (c.size() != 0 && c == c_t'{null});
    waited_null = 1;
  end
  // An element converted from a fixed-size array is not an array to splice
  bit waited_conv = 0;
  initial begin
    wait (fd.size() != 0 && fd == '{f});
    waited_conv = 1;
  end
  int events_struct = 0;
  initial
    forever begin
      @(s == s_t'{1, 2});
      ++events_struct;
    end
  int ticks_struct = 0;
  // verilog_format: off
  always @(posedge clk iff (s == s_t'{x: 1, y: 2})) ++ticks_struct;
  // verilog_format: on

  initial begin
    #1;
    // Changes that leave each comparison false wake nothing
    d = '{8'hd0};
    a["k"] = 4;
    wa[2] = 7;
    s = '{1, 3};
    es = '{1, 3};
    #1 clk = 1;
    #1 clk = 0;
    `checkd(waited_dyn, 0);
    `checkd(waited_dyn_keyed, 0);
    `checkd(waited_dyn_splice, 0);
    `checkd(waited_assoc, 0);
    `checkd(waited_wild, 0);
    `checkd(events_struct, 0);
    `checkd(ticks_struct, 0);
    `checkd(waited_escaped, 0);
    `checkd(waited_empty, 0);
    `checkd(waited_null, 0);
    `checkd(waited_conv, 0);
    `checkd(waited_key, 0);
    d = '{8'hd0, 8'h35};
    a["k"] = 5;
    wa.delete(2);
    wa[3] = 7;
    s.y = 2;
    es = '{1, 2};
    de = '{};
    c = '{null};
    fd = '{f};
    ak = ak_want;
    #1;
    `checkd(waited_escaped, 1);
    `checkd(waited_empty, 1);
    `checkd(waited_null, 1);
    `checkd(waited_conv, 1);
    `checkd(waited_key, 1);
    `checkd(waited_dyn, 1);
    `checkd(waited_dyn_keyed, 1);
    `checkd(waited_dyn_splice, 1);
    `checkd(waited_assoc, 1);
    `checkd(waited_wild, 1);
    `checkd(events_struct, 1);
    `checkd(ticks_struct, 0);
    #1 clk = 1;
    #1 clk = 0;
    `checkd(ticks_struct, 1);
    // An update leaving the comparison true wakes nothing; making it false wakes again
    s = '{1, 2};
    #1;
    `checkd(events_struct, 1);
    s.x = 0;
    #1;
    `checkd(events_struct, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
