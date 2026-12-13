// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// Values of another type, each keeping its own width, then assigned to an element, so extended
// by its own signedness: the minimum, -1, -3, 0 and the maximum, against a cast as the oracle,
// into a queue and a dynamic array, and after an array item of the element type
`define CHECK_VALUES(item_t, elem_t) \
  begin \
    typedef item_t T_ITEM; \
    typedef elem_t T_ELEM; \
    T_ITEM v[5]; \
    T_ELEM q[$]; \
    T_ELEM r[$]; \
    T_ELEM d[]; \
    v[0] = '0; \
    v[0][$bits(T_ITEM) - 1] = 1'b1; \
    v[1] = '1; \
    v[2] = T_ITEM'(-3); \
    v[3] = '0; \
    v[4] = '1; \
    v[4][$bits(T_ITEM) - 1] = 1'b0; \
    r = {v[0], v[1], v[2], v[3], v[4]}; \
    `checkh(r.size(), 5); \
    foreach (v[i]) `checkh(r[i], T_ELEM'(v[i])); \
    d = {v[0], v[1], v[2], v[3], v[4]}; \
    `checkh(d.size(), 5); \
    foreach (v[i]) `checkh(d[i], T_ELEM'(v[i])); \
    q = '{T_ELEM'(v[4])}; \
    r = {q, v[0], v[1]}; \
    `checkh(r.size(), 3); \
    `checkh(r[0], T_ELEM'(v[4])); \
    `checkh(r[1], T_ELEM'(v[0])); \
    `checkh(r[2], T_ELEM'(v[1])); \
  end
// verilog_format: on

// Concatenation value items keep their self-determined type and width (IEEE 1800-2023 10.10,
// 10.10.3), and are extended as assigned (IEEE 1800-2023 10.7)

module t;
  typedef logic signed [11:0] s12_t;
  typedef byte bq_t[$];
  typedef struct packed {
    byte m;
    byte n;
  } pair_t;
  localparam byte P = -2;
  function automatic byte f(byte x);
    return x;
  endfunction

  initial begin
    begin  // A byte -1 into an int unsigned element
      byte v;
      int unsigned uq[$];
      v = -1;
      // verilator lint_off WIDTHEXPAND
      uq = {v, v};
      // verilator lint_on WIDTHEXPAND
      `checkh(uq.size(), 2);
      `checkh(uq[0], 32'hffffffff);
      `checkh(uq[1], 32'hffffffff);
      // verilator lint_off WIDTHEXPAND
      uq = {8'shff, 8'sh01};
      // verilator lint_on WIDTHEXPAND
      `checkh(uq.size(), 2);
      `checkh(uq[0], 32'hffffffff);
      `checkh(uq[1], 32'h00000001);
    end
    begin  // Each item keeps its own width, so does not overflow into the element's
      logic [7:0] a, b;
      logic [15:0] q16[$];
      longint q64[$];
      a = 8'hff;
      b = 8'h01;
      // verilator lint_off WIDTHEXPAND
      q16 = {a + b, 16'h0};
      // verilator lint_on WIDTHEXPAND
      `checkh(q16.size(), 2);
      `checkh(q16[0], 16'h0000);
      `checkh(q16[1], 16'h0000);
      q64 = {2147483647 + 1, 64'sd0};
      `checkh(q64.size(), 2);
      `checkh(q64[0], 64'hffffffff80000000);
      `checkh(q64[1], 64'h0);
      q16 = {a & 0, 16'h0};
      `checkh(q16.size(), 2);
      `checkh(q16[0], 16'h0);
    end
    begin  // An item of its own width appended to a queue of the element type
      logic [7:0] cnt;
      int unsigned qu[$];
      int qi[$];
      logic [15:0] q16[$];
      cnt = 8'hff;
      qu = {qu, cnt + 1};
      qi = {qi, cnt + 1};
      q16 = {q16, cnt + 1};
      `checkh(qu[0], 32'h100);
      `checkh(qi[0], 32'h100);
      `checkh(q16[0], 16'h100);
      qu = {cnt + 1};
      `checkh(qu.size(), 1);
      `checkh(qu[0], 32'h100);
    end
    begin  // Self-determined operators
      logic [7:0] a8, c8, u8;
      logic [15:0] q16[$];
      logic [31:0] q32[$];
      a8 = 8'hff;
      c8 = 8'h01;
      u8 = 8'hf0;
      // verilator lint_off WIDTHEXPAND
      q16 = {~c8};
      `checkh(q16.size(), 1);
      `checkh(q16[0], 16'h00fe);
      q16 = {a8 + c8};
      `checkh(q16[0], 16'h0000);
      q32 = {-u8};
      `checkh(q32[0], 32'h00000010);
      q16 = {~c8, 16'h0};
      `checkh(q16.size(), 2);
      `checkh(q16[0], 16'h00fe);
      q16 = {a8 + c8, 16'h0};
      `checkh(q16[0], 16'h0000);
      q32 = {-u8, 32'h0};
      `checkh(q32[0], 32'h00000010);
      // verilator lint_on WIDTHEXPAND
    end
    begin  // Constants, casts, function results, parameters, struct members and type definitions
      int unsigned q[$];
      pair_t s;
      s12_t sv;
      int x;
      s = '{m: -8'sd4, n: 8'sd1};
      sv = -12'sd5;
      x = -7;
      // verilator lint_off WIDTHEXPAND
      q = {-8'sd3, byte'(x), f(-6), P, s.m, sv};
      // verilator lint_on WIDTHEXPAND
      `checkh(q.size(), 6);
      `checkh(q[0], 32'hfffffffd);
      `checkh(q[1], 32'hfffffff9);
      `checkh(q[2], 32'hfffffffa);
      `checkh(q[3], 32'hfffffffe);
      `checkh(q[4], 32'hfffffffc);
      `checkh(q[5], 32'hfffffffb);
      `checkh(s.n, 8'h01);
      `checkh(x, 32'hfffffff9);
    end
    begin  // Values of a typed assignment pattern keep its element type (IEEE 1800-2023 10.9)
      byte a, b;
      int unsigned r[$];
      a = 8'h7f;
      b = 8'h01;
      // verilator lint_off WIDTHEXPAND
      r = {bq_t'{a + b}};
      `checkh(r.size(), 1);
      `checkh(r[0], 32'hffffff80);
      r = {bq_t'{a + b}, 32'h5};
      `checkh(r.size(), 2);
      `checkh(r[0], 32'hffffff80);
      `checkh(r[1], 32'h5);
      r = {bq_t'{a + b, -2}};
      `checkh(r.size(), 2);
      `checkh(r[0], 32'hffffff80);
      `checkh(r[1], 32'hfffffffe);
      // verilator lint_on WIDTHEXPAND
    end
    begin  // A queue between signed scalars into a dynamic array, all known only at run time
      typedef int unsigned u32_t;
      bit rev;
      int k;
      byte a;
      shortint b;
      int unsigned q[$];
      int unsigned d[];
      // The order of the cases is chosen at run time
      rev = $test$plusargs("reverse");
      for (int i = 0; i < 5; ++i) begin
        k = rev ? 4 - i : i;
        a = byte'(k * 3 - 6);
        b = shortint'(-k);
        q = '{k + 16};
        // verilator lint_off WIDTHEXPAND
        d = {a, q, b};
        // verilator lint_on WIDTHEXPAND
        `checkh(d.size(), 3);
        `checkh(d[0], u32_t'(a));
        `checkh(d[1], q[0]);
        `checkh(d[2], u32_t'(b));
        case (k)
          0: begin
            `checkh(d[0], 32'hfffffffa);
            `checkh(d[1], 32'h10);
            `checkh(d[2], 32'h0);
          end
          1: begin
            `checkh(d[0], 32'hfffffffd);
            `checkh(d[1], 32'h11);
            `checkh(d[2], 32'hffffffff);
          end
          2: begin
            `checkh(d[0], 32'h0);
            `checkh(d[1], 32'h12);
            `checkh(d[2], 32'hfffffffe);
          end
          3: begin
            `checkh(d[0], 32'h3);
            `checkh(d[1], 32'h13);
            `checkh(d[2], 32'hfffffffd);
          end
          default: begin
            `checkh(d[0], 32'h6);
            `checkh(d[1], 32'h14);
            `checkh(d[2], 32'hfffffffc);
          end
        endcase
      end
    end
    // Signed values into wider unsigned elements, each storage pair
    // verilator lint_off WIDTHEXPAND
    `CHECK_VALUES(logic signed [7:0], logic [15:0])
    `CHECK_VALUES(byte, bit [31:0])
    `CHECK_VALUES(shortint, int unsigned)
    `CHECK_VALUES(logic signed [8:0], logic [15:0])
    `CHECK_VALUES(logic signed [16:0], logic [31:0])
    `CHECK_VALUES(logic signed [19:0], logic [31:0])
    `CHECK_VALUES(int, bit [63:0])
    `CHECK_VALUES(logic signed [32:0], logic [62:0])
    `CHECK_VALUES(logic signed [32:0], logic [63:0])
    `CHECK_VALUES(longint, logic [95:0])
    `CHECK_VALUES(logic signed [64:0], logic [95:0])
    `CHECK_VALUES(logic signed [95:0], logic [159:0])
    // Controls: signed elements, unsigned values, narrower elements
    `CHECK_VALUES(byte, int)
    `CHECK_VALUES(logic signed [64:0], logic signed [95:0])
    `CHECK_VALUES(logic [15:0], int)
    `CHECK_VALUES(logic [32:0], logic signed [63:0])
    // verilator lint_on WIDTHEXPAND
    // verilator lint_off WIDTHTRUNC
    `CHECK_VALUES(logic signed [95:0], logic [64:0])
    // verilator lint_on WIDTHTRUNC
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
