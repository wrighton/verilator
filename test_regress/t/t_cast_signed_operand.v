// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// What surrounds a cast, or a value given to a structure member, changes neither
// the signedness nor the value of its operand (IEEE 1800-2023 6.24.1, 10.9.2, 11.8.1).

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Nested casts, which take forever if each sizes its operand more than once
`define HALF4(x) 32'(32'(32'(32'((x) >>> 1) >>> 1) >>> 1) >>> 1)
`define HALF16(x) `HALF4(`HALF4(`HALF4(`HALF4(x))))
`define HALF48(x) `HALF16(`HALF16(`HALF16(x)))

module t;
  typedef int unsigned uint_t;
  typedef struct packed {
    uint_t two;
    logic [31:0] four;
    bit [15:0] half;
  } packed_t;
  typedef struct packed {
    int two;
    bit signed [63:0] big;
  } signed_t;

  localparam int MINUS = -21;
  localparam packed_t CONST = '{two: MINUS / 10, four: MINUS % 10, half: 16'(MINUS / 10)};

  int s;  // Negative
  byte b;  // Negative
  bit [31:0] u;
  logic [31:0] r;
  logic [63:0] wide;
  logic [7:0] vec;
  int fixed[8];
  int low[-2:5];
  int dyn[];
  int que[$];
  int assoc[uint_t];
  packed_t p;
  signed_t q;

  initial begin
    dyn = new[256];
    for (int i = 0; i < 256; ++i) begin
      dyn[i] = 100 + i;
      que.push_back(100 + i);
      assoc[i] = 100 + i;
    end
    foreach (fixed[i]) fixed[i] = 100 + i;
    foreach (low[i]) low[i] = 100 + i;
    vec = 8'b0010_0000;
    s = $c("-21");
    b = $c("-56");
    u = $c("7");

    // Index: 7 + (-21 / 10) is 5
    `checkd(fixed[u + 32'(s / 10)], 105);
    `checkd(low[u + 32'(s / 10)], 105);
    `checkd(dyn[u + 32'(s / 10)], 105);
    `checkd(que[u + 32'(s / 10)], 105);
    `checkd(assoc[u + 32'(s / 10)], 105);
    `checkd(vec[u + 32'(s / 10)], 1'b1);
    `checkd(vec[(u + 32'(s / 10)) -: 2], 2'b10);
    // -21 % 10 is -1, and -21 >>> 4 is -2
    `checkd(fixed[u + 32'(s % 10)], 106);
    `checkd(fixed[u + 32'(s >>> 4)], 105);
    `checkd(dyn[u + 32'(s % 10)], 106);
    `checkd(que[u + 32'(s >>> 4)], 105);
    fixed[u + 32'(s / 10)] = 5;
    `checkd(fixed[5], 5);

    `checkd(fixed[u + `HALF48(s)], 106);

    // Cast inside a cast, a shift amount, and a concatenation
    r = 32'(u + 32'(s / 10));
    `checkd(r, 32'd5);
    r = 32'(u + 32'(s % 10) * 2);
    `checkd(r, 32'd5);
    r = 32'(u + 32'(b >>> 5));
    `checkd(r, 32'd5);
    r = 32'(u + 32'(s < 0 ? s / 10 : 0));
    `checkd(r, 32'd5);
    r = 32'h100 >> (u + 32'(s / 10));
    `checkd(r, 32'd8);
    wide = {u + 32'(s / 10), u};
    `checkd(wide, {32'd5, 32'd7});

    // Members of a packed structure take the value as by assigning it
    p = '{two: s / 10, four: s / 10, half: 16'(s / 10)};
    `checkd(p.two, 32'hffff_fffe);
    `checkd(p.four, 32'hffff_fffe);
    `checkd(p.half, 16'hfffe);
    p = '{s % 10, s >>> 4, 16'd3};
    `checkd(p.two, 32'hffff_ffff);
    `checkd(p.four, 32'hffff_fffe);
    p = '{half: 0, default: s / 10};
    `checkd(p.two, 32'hffff_fffe);
    p = packed_t'{two: s >>> 4, default: 0};
    `checkd(p.two, 32'hffff_fffe);
    `checkd(CONST.two, 32'hffff_fffe);
    `checkd(CONST.four, 32'hffff_ffff);
    `checkd(CONST.half, 16'hfffe);

    // An unsigned division stays so when given to a signed member
    u = $c("0xffffffeb");
    q = '{two: u / 10, big: {u, u} / 10};
    `checkd(q.two, 429496727);
    `checkd(q.big, 64'd1844674398781020567);
    q = signed_t'{two: u % 10, big: 0};
    `checkd(q.two, 5);

    // An unsigned index is not negative: 8'(-56) is 200, and 8'(-56 >>> 1) is 228
    `checkd(que[unsigned'(byte'(s - 35))], 300);
    `checkd(dyn[unsigned'(byte'(s - 35))], 300);
    `checkd(que[unsigned'(byte'(b >>> 1))], 328);
    `checkd(dyn[$unsigned(8'(b >>> 1))], 328);
    que[unsigned'(byte'(s - 35))] = 1;
    dyn[unsigned'(byte'(s - 35))] = 2;
    `checkd(que[200], 1);
    `checkd(dyn[200], 2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
