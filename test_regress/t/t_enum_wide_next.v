// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 12) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Test: 320-bit enum walk
  typedef enum logic [319:0] {
    StA = 320'h1,
    StB = {64'h5a5a_5a5a_5a5a_5a5a, 256'h2},
    StC = {64'ha5a5_a5a5_a5a5_a5a5, 256'h4}
  } st_e;
  // Visits every item, from the last one backwards, and counts those with this value
  function automatic bit is_no_item(st_e value);
    st_e item = value.last();
    int found = 0;
    repeat (value.num()) begin
      found += int'(item == value);
      item = item.prev();
    end
    `checkh(item, value.last());
    return found == 0;
  endfunction

  initial begin
    st_e v;
    v = StC;
    `checkh(is_no_item(StB), 1'b0);
    `checkh(is_no_item(st_e'(320'h8)), 1'b1);
    `checks(v.name(), "StC");
  end

  // Test: non-monotonic values in a 65-bit enum
  typedef enum logic [64:0] {
    E65A = 65'h1_0000_0000_0000_0000,
    E65B = 65'h3,
    E65C = 65'h1_0000_0000_0000_0002
  } e65_t;
  e65_t e65_seq[3] = '{E65A, E65B, E65C};
  e65_t e65 = E65A;
  always @(posedge clk) begin
    `checkh(e65, e65_seq[cyc % 3]);
    `checkh(e65.next(), e65_seq[(cyc + 1) % 3]);
    `checkh(e65.prev(), e65_seq[(cyc + 2) % 3]);
    `checkh(e65.next(0), e65);
    `checkh(e65.prev(0), e65);
    `checkh(e65.next(3), e65);
    `checkh(e65.next(4), e65_seq[(cyc + 1) % 3]);
    `checkh(e65.prev(5), e65_seq[(cyc + 1) % 3]);
    `checkh(e65.first(), E65A);
    `checkh(e65.last(), E65C);
    `checkh(e65_t'(65'h1_0000_0000_0000_0003 + 65'(cyc)).next(), 65'h0);
    `checkh(e65_t'(65'h1_0000_0000_0000_0003 + 65'(cyc)).prev(2), 65'h0);
    e65 <= e65.next();
  end

  // Test: signed 96-bit enum with negative members
  typedef enum bit signed [95:0] {
    S96P = 96'sh7fff_0000_0000_0000_0000_0001,
    S96N = -96'sd7,
    S96Z = 96'sd0,
    S96M = -96'sd1
  } s96_t;
  s96_t s96_seq[4] = '{S96P, S96N, S96Z, S96M};
  s96_t s96 = S96M;
  always @(posedge clk) begin
    `checkh(s96, s96_seq[(cyc * 3 + 3) % 4]);
    `checkh(s96.prev(), s96_seq[(cyc * 3 + 2) % 4]);
    `checkh(s96.next(2), s96_seq[(cyc * 3 + 1) % 4]);
    `checkh(s96.prev(6), s96_seq[(cyc * 3 + 1) % 4]);
    `checks(s96.next().name(), s96.prev(3).name());
    s96 <= s96.prev();
  end

  // Test: sparse 128-bit enum without a zero member
  typedef enum logic [127:0] {
    W128A = 128'h8000_0000_0000_0000_0000_0000_0000_0000,
    W128B = 128'h1,
    W128C = 128'h0000_0001_0000_0000_0000_0000_0000_0000,
    W128D = 128'hffff_ffff_ffff_ffff_ffff_ffff_ffff_fffe,
    W128E = 128'h0000_0000_0000_0001_0000_0000_0000_0000
  } w128_t;
  w128_t w128_seq[5] = '{W128A, W128B, W128C, W128D, W128E};
  w128_t w128 = W128A;
  always @(posedge clk) begin
    `checkh(w128, w128_seq[(cyc * 2) % 5]);
    `checkh(w128.next(7), w128_seq[(cyc * 2 + 2) % 5]);
    `checkh(w128.prev(1), w128_seq[(cyc * 2 + 4) % 5]);
    `checkh(w128_t'(128'h2 << cyc).next(), 128'h0);
    `checkh(w128.next().prev().next().next().prev(2).next().next().next(),
            w128_seq[(cyc * 2 + 3) % 5]);
    w128 <= w128.next(2);
  end

  // Test: 319-bit enum with side effects evaluated once
  typedef enum logic [318:0] {
    V319A = {1'b1, 318'h5},
    V319B = 319'h7,
    V319C = {3'b101, 316'h0},
    V319D = 319'h0
  } v319_t;
  v319_t v319_seq[4] = '{V319A, V319B, V319C, V319D};
  int calls = 0;
  function automatic v319_t pick(int i);
    ++calls;
    return v319_seq[i % 4];
  endfunction
  always @(posedge clk) begin
    v319_t got;
    got = pick(cyc).next();
    `checkh(got, v319_seq[(cyc + 1) % 4]);
    got = pick(cyc).prev(3);
    `checkh(got, v319_seq[(cyc + 1) % 4]);
    `checkd(calls, 2 * cyc + 2);
    `checkh(v319_t'(319'h1 << (cyc + 3)).next(), 319'h0);
  end

endmodule
