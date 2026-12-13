// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkq(gotq,expq) begin `checkh(gotq.size(), 10); foreach (expq[i]) `checkh(gotq[i], expq[i]); end
// Queue, dynamic, fixed-size and associative array items of another element type, each
// element as assigned to one of the target's elements, so extended by its own signedness:
// the minimum, -1, -3, 0 and the maximum, each spliced twice, against a cast as the oracle
`define CHECK_ITEMS(item_t, elem_t) \
  begin \
    typedef item_t T_ITEM; \
    typedef elem_t T_ELEM; \
    T_ITEM v[5]; \
    T_ITEM iq[$]; \
    T_ITEM id[]; \
    T_ITEM ifx[5]; \
    T_ITEM ia[bit [3:0]]; \
    T_ITEM iw[*]; \
    T_ELEM exp[$]; \
    T_ELEM r[$]; \
    T_ELEM d[]; \
    v[0] = '0; \
    v[0][$bits(T_ITEM) - 1] = 1'b1; \
    v[1] = '1; \
    v[2] = T_ITEM'(-3); \
    v[3] = '0; \
    v[4] = '1; \
    v[4][$bits(T_ITEM) - 1] = 1'b0; \
    foreach (v[i]) begin \
      iq.push_back(v[i]); \
      ia[4'(i)] = v[i]; \
      iw[i] = v[i]; \
      exp.push_back(T_ELEM'(v[i])); \
    end \
    id = iq; \
    ifx = v; \
    exp = {exp, exp}; \
    r = {iq, iq}; \
    `checkq(r, exp) \
    r = {id, id}; \
    `checkq(r, exp) \
    r = {ifx, ifx}; \
    `checkq(r, exp) \
    r = {ia, ia}; \
    `checkq(r, exp) \
    r = {iw, iw}; \
    `checkq(r, exp) \
    d = {iq, iq}; \
    `checkq(d, exp) \
    d = {ifx, ifx}; \
    `checkq(d, exp) \
    d = {iw, iw}; \
    `checkq(d, exp) \
  end
// verilog_format: on

// Concatenation items converted to the element type are extended as assigned (IEEE 1800-2023
// 10.7, 10.10)

module t;
  initial begin
    begin  // A byte -1 into an int unsigned element
      byte bq[$];
      int unsigned uq[$];
      bq = '{-1};
      // verilator lint_off WIDTHEXPAND
      uq = {bq};
      // verilator lint_on WIDTHEXPAND
      `checkh(uq.size(), 1);
      `checkh(uq[0], 32'hffffffff);
    end
    begin  // Boundary values, against literals
      byte bq[$];
      bit [31:0] r32[$];
      int iq[$];
      bit [63:0] r64[$];
      bq = '{-128, -1, 127};
      iq = '{-2147483648, -1, 2147483647};
      // verilator lint_off WIDTHEXPAND
      r32 = {bq, bq};
      r64 = {iq, iq};
      // verilator lint_on WIDTHEXPAND
      `checkh(r32.size(), 6);
      `checkh(r32[0], 32'hffffff80);
      `checkh(r32[1], 32'hffffffff);
      `checkh(r32[2], 32'h0000007f);
      `checkh(r32[3], 32'hffffff80);
      `checkh(r32[4], 32'hffffffff);
      `checkh(r32[5], 32'h0000007f);
      `checkh(r64.size(), 6);
      `checkh(r64[0], 64'hffffffff80000000);
      `checkh(r64[1], 64'hffffffffffffffff);
      `checkh(r64[2], 64'h000000007fffffff);
      `checkh(r64[3], 64'hffffffff80000000);
      `checkh(r64[4], 64'hffffffffffffffff);
      `checkh(r64[5], 64'h000000007fffffff);
    end
    begin  // A descending fixed-size item of equal elements, whatever their order
      byte fd[4:3];
      int unsigned r[$];
      fd = '{-3, -3};
      // verilator lint_off WIDTHEXPAND
      r = {fd, fd};
      // verilator lint_on WIDTHEXPAND
      `checkh(r.size(), 4);
      foreach (r[i]) `checkh(r[i], 32'hfffffffd);
    end
    // Signed items into wider unsigned elements, each storage pair
    // verilator lint_off WIDTHEXPAND
    `CHECK_ITEMS(logic signed [7:0], logic [15:0])
    `CHECK_ITEMS(byte, bit [31:0])
    `CHECK_ITEMS(shortint, int unsigned)
    `CHECK_ITEMS(logic signed [8:0], logic [15:0])
    `CHECK_ITEMS(logic signed [16:0], logic [31:0])
    `CHECK_ITEMS(logic signed [19:0], logic [31:0])
    `CHECK_ITEMS(int, bit [63:0])
    `CHECK_ITEMS(logic signed [32:0], logic [62:0])
    `CHECK_ITEMS(logic signed [32:0], logic [63:0])
    `CHECK_ITEMS(longint, logic [95:0])
    `CHECK_ITEMS(logic signed [64:0], logic [95:0])
    `CHECK_ITEMS(logic signed [95:0], logic [159:0])
    // Controls: signed elements, unsigned items, narrower elements
    `CHECK_ITEMS(byte, int)
    `CHECK_ITEMS(logic signed [64:0], logic signed [95:0])
    `CHECK_ITEMS(logic [15:0], int)
    `CHECK_ITEMS(logic [32:0], logic signed [63:0])
    // verilator lint_on WIDTHEXPAND
    // verilator lint_off WIDTHTRUNC
    `CHECK_ITEMS(logic signed [95:0], logic [64:0])
    // verilator lint_on WIDTHTRUNC
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
