// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Members of an unpacked struct read while the struct, or a member enclosing them, is forced,
// and the struct read while a member is

module t;
  typedef struct {
    logic [7:0] x;
    logic [7:0] y;
  } in_t;
  typedef struct {
    logic [7:0] a;
    in_t inner;
    logic [7:0] b;
  } st_t;
  typedef struct {
    logic [7:0] a;
    logic [7:0] arr[3];
  } ar_t;

  st_t whole;  // Forced as a whole
  st_t fwhole;
  st_t part;  // A member forced
  in_t fpart;
  st_t listed;  // A member forced, read beside another in one call
  st_t both;  // Forced as a whole and by a member
  st_t fboth;
  in_t fbinner;
  ar_t arr;  // With an array member, forced as a whole
  ar_t farr;
  logic [7:0] loc[3];
  st_t copy;
  logic [7:0] sum;

  initial begin
    whole.a = 8'h11;
    whole.inner.x = 8'h12;
    whole.inner.y = 8'h13;
    whole.b = 8'h14;
    fwhole.a = 8'h21;
    fwhole.inner.x = 8'h22;
    fwhole.inner.y = 8'h23;
    fwhole.b = 8'h24;
    part = whole;
    fpart.x = 8'h32;
    fpart.y = 8'h33;
    listed = whole;
    both = whole;
    fboth = fwhole;
    fbinner.x = 8'h62;
    fbinner.y = 8'h63;
    arr.a = 8'h11;
    arr.arr = '{8'h15, 8'h16, 8'h17};
    farr.a = 8'h21;
    farr.arr = '{8'h25, 8'h26, 8'h27};
    #1;
    force whole = fwhole;
    force part.inner = fpart;
    force listed.b = 8'h44;
    force arr = farr;
    #1;
    `checkh(arr.a, 8'h21);
    `checkh(arr.arr[2], 8'h27);
    loc = arr.arr;
    `checkh(loc[2], 8'h27);
    sum = arr.arr[0] + 8'h1;
    `checkh(sum, 8'h26);
    // The struct read as a whole has its forced member
    copy = part;
    `checkh({copy.a, copy.inner.x, copy.inner.y, copy.b}, 32'h11323314);
    // Of forces of the whole and of a member, the later applies to the member
    force both.inner = fbinner;
    #1;
    copy = both;
    `checkh({copy.a, copy.inner.x, both.inner.y}, 24'h116263);
    force both = fboth;
    #1;
    copy = both;
    `checkh({copy.a, copy.inner.x, both.inner.y, both.b}, 32'h21222324);
    force both.inner = fbinner;
    #1;
    copy = both;
    `checkh({copy.a, copy.inner.x, both.inner.y, both.b}, 32'h21626324);
    // Released, the member is forced by the force of the whole again
    release both.inner;
    #1;
    `checkh({both.a, both.inner.x}, 16'h2122);
    release both;
    #1;
    `checkh({both.a, both.inner.x}, 16'h2122);
    `checkh(whole.a, 8'h21);
    `checkh(whole.inner.x, 8'h22);
    `checkh(whole.inner.y, 8'h23);
    `checkh(whole.b, 8'h24);
    sum = whole.a + whole.b;
    `checkh(sum, 8'h45);
    `checkh(part.inner.x, 8'h32);
    `checkh(part.inner.y, 8'h33);
    `checkh(part.a, 8'h11);
    `checkh({listed.a, listed.b}, 16'h1144);
    // The forced values follow their expressions
    fwhole.a = 8'h25;
    fwhole.inner.y = 8'h26;
    fpart.x = 8'h34;
    #1;
    `checkh({whole.a, whole.inner.y, part.inner.x}, 24'h252634);
    // Released variables keep the values until written
    release whole;
    release part.inner;
    release listed.b;
    #1;
    `checkh({whole.a, whole.inner.y, part.inner.x, listed.b}, 32'h25263444);
    whole.a = 8'h51;
    part.inner.x = 8'h52;
    #1;
    `checkh({whole.a, part.inner.x}, 16'h5152);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
